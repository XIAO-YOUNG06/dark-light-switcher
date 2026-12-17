<#
    ThemeTray.ps1 — 深色 / 浅色主题切换（托盘小程序）

    · 左键单击托盘图标：立刻在深色 / 浅色之间切换
    · 右键单击：选择 深色 / 浅色 / 自动（固定时间）/ 自动（日出日落）
    · 自动模式：每 20 秒检查一次，到点自动切换

    参数：
      -TestMode          自检模式，打印诊断信息后自动退出
      -TestSeconds       自检运行秒数（默认 4）
#>

#Requires -Version 5.1
param(
    [switch]$TestMode,
    [int]$TestSeconds = 4,
    [switch]$ShowSettings    # 启动后直接弹出设置窗口
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

. (Join-Path $PSScriptRoot 'ThemeCore.ps1')

$script:Root      = $PSScriptRoot
$script:IconCache = @{}
$script:Tray      = $null
$script:Context   = $null
$script:Timer     = $null

function Show-MessageBox {
    <# 统一的提示窗口；自检模式下只打印内容，不弹窗 #>
    param([string]$Text, [string]$Title = '深色/浅色切换器')
    if ($TestMode) {
        Write-Host "[TestMode] 本应弹出的提示窗口：$Title"
        Write-Host $Text
        return
    }
    [System.Windows.Forms.MessageBox]::Show($Text, $Title, 'OK', 'Information') | Out-Null
}

function Get-TrayHintText {
    @"
切换器已经启动 ✓

它没有主窗口，只显示在任务栏右下角的「隐藏的图标」里：
  1. 点击时钟左边的 ^ 展开隐藏图标，找到太阳/月亮图标
  2. 想让它一直显示：右键任务栏 → 任务栏设置 → 其他系统托盘图标 → 打开「切换器」

用法：
  · 左键单击图标 = 立刻切换深色 / 浅色
  · 右键单击图标 = 菜单（深色 / 浅色 / 自动 / 设置 / 退出）
"@
}

function Get-AlreadyRunningText {
    @"
切换器已经在运行了，不需要再启动一次。

图标在任务栏右下角的「隐藏的图标」里（点时钟左边的 ^ 展开）。
想让它一直显示：右键任务栏 → 任务栏设置 → 其他系统托盘图标 → 打开「切换器」。

也可以直接双击「2-立即切换深色浅色.cmd」切换一次，不需要托盘图标。
"@
}

function Get-AppIcon {
    param([string]$Kind = 'split', [int]$Size = 0)
    $key = "$Kind-$Size"
    if ($script:IconCache.ContainsKey($key)) { return $script:IconCache[$key] }
    $name = 'theme.ico'
    if ($Kind -eq 'light') { $name = 'theme-light.ico' }
    if ($Kind -eq 'dark')  { $name = 'theme-dark.ico' }
    $path = Join-Path $script:Root $name
    $icon = $null
    try {
        if (Test-Path -LiteralPath $path) {
            if ($Size -gt 0) { $icon = New-Object System.Drawing.Icon($path, $Size, $Size) }
            else             { $icon = New-Object System.Drawing.Icon($path) }
        }
    } catch { $icon = $null }
    if ($null -eq $icon) { $icon = [System.Drawing.SystemIcons]::Application }
    $script:IconCache[$key] = $icon
    return $icon
}

function Show-Toast {
    param([string]$Title, [string]$Text, [string]$Kind = 'Info')
    if ($null -eq $script:Tray) { return }
    try {
        $script:Tray.BalloonTipTitle = $Title
        $script:Tray.BalloonTipText  = $Text
        $script:Tray.BalloonTipIcon  = $Kind
        $script:Tray.ShowBalloonTip(4000)
    } catch { }
}

# --------------------------------------------------------------------------
# 业务动作
# --------------------------------------------------------------------------
function Invoke-ThemeSet {
    <# 统一入口：切换主题 + 复查是否真的生效；必要时自动降级并提示 #>
    param(
        [Parameter(Mandatory = $true)][ValidateSet('Dark', 'Light')][string]$Mode,
        $Config
    )

    $result = Invoke-ThemeSwitch -Mode $Mode -Config $Config -Persist

    if ($result.FellBack -and -not $script:WarnedFallback) {
        $script:WarnedFallback = $true
        Write-TCLog 'Windows 主题接口在这台系统上没有生效，已自动改用兼容方式' 'WARN'
        Show-Toast -Title '已自动改用兼容方式' -Text 'Windows 主题接口没生效，改为直接写入当前用户的主题取值（等同于点一下设置里的开关）。' -Kind Warning
    } elseif (-not $result.Ok -and -not $script:WarnedCompat) {
        $script:WarnedCompat = $true
        Write-TCLog '切换调用没有报错，但主题没有变化' 'WARN'
        Show-Toast -Title '主题可能没有变化' -Text '可在“设置…”里把切换方式改成「仅兼容方式」后重试。' -Kind Warning
    }
    return $result
}

function Set-AppTheme {
    param([Parameter(Mandatory = $true)][ValidateSet('Dark', 'Light')][string]$Mode)

    $cfg = Read-ThemeConfig
    $cfg.Mode = $Mode
    Save-ThemeConfig $cfg
    $result = Invoke-ThemeSet -Mode $Mode -Config $cfg

    $label = '浅色'
    if ($Mode -eq 'Dark') { $label = '深色' }
    # 已经提示过“自动降级”或“可能没生效”时，就不再叠加一条普通通知
    if ($result.Ok -and -not $result.FellBack) {
        Show-Toast -Title '主题已切换' -Text "已手动切换为$label（自动切换已暂停）"
    }
    Update-TrayState
}

function Set-AutoMode {
    param([Parameter(Mandatory = $true)][ValidateSet('Sun', 'Clock')][string]$Source)

    $cfg = Read-ThemeConfig
    $cfg.Mode = 'Auto'
    $cfg.AutoSource = $Source
    Save-ThemeConfig $cfg
    Apply-AutoSwitch -Force
    Update-TrayState
}

function Apply-AutoSwitch {
    <# 自动模式到点切换。定时器每 20 秒调用一次；-Force 表示立即对齐一次（不弹通知）#>
    param([switch]$Force)

    $cfg = Read-ThemeConfig
    if ($cfg.Mode -ne 'Auto') { return }

    $night = Get-NightWindow -Config $cfg
    $target = 'Light'
    if ($night.InWindow) { $target = 'Dark' }

    if ((Get-CurrentTheme) -eq $target) {
        if ($Force) { Write-TCLog "自动模式启动检查：已经处于 $target，无需切换" }
        return
    }

    $result = Invoke-ThemeSet -Mode $target -Config $cfg
    Write-TCLog "自动切换到 $target（模式=$($night.Source)，夜间时段 $($night.Start.ToString('MM-dd HH:mm')) → $($night.End.ToString('MM-dd HH:mm'))）"

    if (-not $Force -and $result.Ok -and -not $result.FellBack) {
        $label = '浅色'
        $why = '天亮了'
        if ($target -eq 'Dark') { $label = '深色' }
        if ($night.Source -eq 'Clock') {
            if ($target -eq 'Dark') { $why = "已到 $($cfg.NightStart)" } else { $why = "已到 $($cfg.NightEnd)" }
        } else {
            if ($target -eq 'Dark') { $why = "日落 $($night.Start.ToString('HH:mm'))" } else { $why = "日出 $($night.End.ToString('HH:mm'))" }
        }
        Show-Toast -Title "已自动切换为$label" -Text $why
    }

    Update-TrayState
}

function Open-WindowsColorSettings {
    try {
        Start-Process 'ms-settings:colors'
        Write-TCLog '已打开 Windows 颜色设置页'
    } catch {
        Write-TCLog "打开系统设置失败：$($_.Exception.Message)" 'WARN'
    }
}

function Open-LogFile {
    <# 打开运行日志（做成函数，避免事件处理函数直接引用局部变量）#>
    $log = Join-Path $script:Root 'theme.log'
    if (Test-Path -LiteralPath $log) { Start-Process notepad.exe $log | Out-Null }
    else { Show-Toast -Title '暂无日志' -Text '还没有产生运行日志。' }
}

# --------------------------------------------------------------------------
# 设置窗口
# --------------------------------------------------------------------------
function Show-SettingsDialog {
    <#
        构建设置窗口并显示。

        注意：构建和显示必须留在同一个函数里！窗口里的事件处理函数（按钮、下拉框等）
        只能看到“定义它的那个作用域”里的变量；如果拆成两个函数（先构建、返回后再显示），
        函数一返回作用域就没了，处理函数里就会读到 $null，
        报错「不能对 Null 值表达式调用方法」。

        -BuildOnly 只构建不显示（自检用，同时会触发一遍各控件的事件处理函数）。
    #>
    param([switch]$BuildOnly)

    $cfg = Read-ThemeConfig

    $form = New-Object System.Windows.Forms.Form
    $form.Text            = '深色/浅色自动切换 · 设置'
    try { $form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9) } catch { }
    $form.ClientSize      = New-Object System.Drawing.Size(544, 374)
    $form.StartPosition   = 'CenterScreen'
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox     = $false
    $form.MinimizeBox     = $false
    $form.Icon            = Get-AppIcon -Kind 'split' -Size 32

    # ---------- 自动切换方式 ----------
    $grpMode = New-Object System.Windows.Forms.GroupBox
    $grpMode.Text     = '自动切换方式'
    $grpMode.Location = New-Object System.Drawing.Point(14, 12)
    $grpMode.Size     = New-Object System.Drawing.Size(248, 78)

    $rbClock = New-Object System.Windows.Forms.RadioButton
    $rbClock.Text     = '按固定时间'
    $rbClock.Location = New-Object System.Drawing.Point(16, 24)
    $rbClock.AutoSize = $true

    $rbSun = New-Object System.Windows.Forms.RadioButton
    $rbSun.Text     = '按日出日落（推荐）'
    $rbSun.Location = New-Object System.Drawing.Point(16, 48)
    $rbSun.AutoSize = $true

    $grpMode.Controls.Add($rbClock)
    $grpMode.Controls.Add($rbSun)

    # ---------- 固定时间 ----------
    $grpClock = New-Object System.Windows.Forms.GroupBox
    $grpClock.Text     = '固定时间（24 小时制）'
    $grpClock.Location = New-Object System.Drawing.Point(14, 98)
    $grpClock.Size     = New-Object System.Drawing.Size(248, 104)

    $lblStart = New-Object System.Windows.Forms.Label
    $lblStart.Text = '进入深色：'
    $lblStart.Location = New-Object System.Drawing.Point(16, 30)
    $lblStart.AutoSize = $true

    $txtStart = New-Object System.Windows.Forms.TextBox
    $txtStart.Location = New-Object System.Drawing.Point(108, 26)
    $txtStart.Size     = New-Object System.Drawing.Size(72, 24)
    $txtStart.Text     = $cfg.NightStart

    $lblStartHint = New-Object System.Windows.Forms.Label
    $lblStartHint.Text = '例如 19:00'
    $lblStartHint.ForeColor = [System.Drawing.Color]::Gray
    $lblStartHint.Location = New-Object System.Drawing.Point(188, 30)
    $lblStartHint.AutoSize = $true

    $lblEnd = New-Object System.Windows.Forms.Label
    $lblEnd.Text = '回到浅色：'
    $lblEnd.Location = New-Object System.Drawing.Point(16, 64)
    $lblEnd.AutoSize = $true

    $txtEnd = New-Object System.Windows.Forms.TextBox
    $txtEnd.Location = New-Object System.Drawing.Point(108, 60)
    $txtEnd.Size     = New-Object System.Drawing.Size(72, 24)
    $txtEnd.Text     = $cfg.NightEnd

    $lblEndHint = New-Object System.Windows.Forms.Label
    $lblEndHint.Text = '例如 06:00'
    $lblEndHint.ForeColor = [System.Drawing.Color]::Gray
    $lblEndHint.Location = New-Object System.Drawing.Point(188, 64)
    $lblEndHint.AutoSize = $true

    $grpClock.Controls.Add($lblStart); $grpClock.Controls.Add($txtStart); $grpClock.Controls.Add($lblStartHint)
    $grpClock.Controls.Add($lblEnd);   $grpClock.Controls.Add($txtEnd);   $grpClock.Controls.Add($lblEndHint)

    # ---------- 位置 ----------
    $grpLoc = New-Object System.Windows.Forms.GroupBox
    $grpLoc.Text     = '位置（日出日落模式使用）'
    $grpLoc.Location = New-Object System.Drawing.Point(276, 12)
    $grpLoc.Size     = New-Object System.Drawing.Size(254, 190)

    $lblCity = New-Object System.Windows.Forms.Label
    $lblCity.Text = '城市：'
    $lblCity.Location = New-Object System.Drawing.Point(14, 30)
    $lblCity.AutoSize = $true

    $cmbCity = New-Object System.Windows.Forms.ComboBox
    $cmbCity.DropDownStyle = 'DropDownList'
    $cmbCity.Location = New-Object System.Drawing.Point(70, 26)
    $cmbCity.Size     = New-Object System.Drawing.Size(168, 24)

    $lblLat = New-Object System.Windows.Forms.Label
    $lblLat.Text = '纬度：'
    $lblLat.Location = New-Object System.Drawing.Point(14, 66)
    $lblLat.AutoSize = $true

    $txtLat = New-Object System.Windows.Forms.TextBox
    $txtLat.Location = New-Object System.Drawing.Point(70, 62)
    $txtLat.Size     = New-Object System.Drawing.Size(100, 24)
    $txtLat.Text     = ('{0:0.####}' -f [double]$cfg.Latitude)

    $lblLon = New-Object System.Windows.Forms.Label
    $lblLon.Text = '经度：'
    $lblLon.Location = New-Object System.Drawing.Point(14, 98)
    $lblLon.AutoSize = $true

    $txtLon = New-Object System.Windows.Forms.TextBox
    $txtLon.Location = New-Object System.Drawing.Point(70, 94)
    $txtLon.Size     = New-Object System.Drawing.Size(100, 24)
    $txtLon.Text     = ('{0:0.####}' -f [double]$cfg.Longitude)

    $lblSun = New-Object System.Windows.Forms.Label
    $lblSun.Location = New-Object System.Drawing.Point(14, 128)
    $lblSun.Size     = New-Object System.Drawing.Size(226, 52)
    $lblSun.Text     = '（选择城市后自动显示今日日出日落）'
    $lblSun.ForeColor = [System.Drawing.Color]::FromArgb(60, 60, 60)

    $grpLoc.Controls.Add($lblCity); $grpLoc.Controls.Add($cmbCity)
    $grpLoc.Controls.Add($lblLat);  $grpLoc.Controls.Add($txtLat)
    $grpLoc.Controls.Add($lblLon);  $grpLoc.Controls.Add($txtLon)
    $grpLoc.Controls.Add($lblSun)

    # ---------- 其它选项 ----------
    $lblScope = New-Object System.Windows.Forms.Label
    $lblScope.Text     = '切换范围：Windows 模式（系统、任务栏、开始菜单）与默认应用模式会一起切换。'
    $lblScope.Location = New-Object System.Drawing.Point(16, 212)
    $lblScope.AutoSize = $true

    $lblMethod = New-Object System.Windows.Forms.Label
    $lblMethod.Text     = '切换方式：'
    $lblMethod.Location = New-Object System.Drawing.Point(16, 240)
    $lblMethod.AutoSize = $true

    $cmbMethod = New-Object System.Windows.Forms.ComboBox
    $cmbMethod.DropDownStyle = 'DropDownList'
    $cmbMethod.Location = New-Object System.Drawing.Point(96, 236)
    $cmbMethod.Size     = New-Object System.Drawing.Size(200, 24)
    $cmbMethod.Items.Add('自动（推荐）')     | Out-Null
    $cmbMethod.Items.Add('仅 Windows 接口') | Out-Null
    $cmbMethod.Items.Add('仅兼容方式')       | Out-Null
    $cmbMethod.SelectedIndex = 0
    if ($cfg.SwitchMethod -eq 'ApiOnly')    { $cmbMethod.SelectedIndex = 1 }
    if ($cfg.SwitchMethod -eq 'CompatOnly') { $cmbMethod.SelectedIndex = 2 }

    $lblMethodHint = New-Object System.Windows.Forms.Label
    $lblMethodHint.Text      = "自动：先试 Windows 自己的主题接口，没生效就改用兼容方式并提示你。`r`n兼容方式写的是保存这个设置的那个用户级取值，不涉及系统文件、不需要管理员。"
    $lblMethodHint.ForeColor = [System.Drawing.Color]::Gray
    $lblMethodHint.Location  = New-Object System.Drawing.Point(32, 262)
    $lblMethodHint.Size      = New-Object System.Drawing.Size(500, 34)

    $lblStatus = New-Object System.Windows.Forms.Label
    $lblStatus.Location = New-Object System.Drawing.Point(16, 302)
    $lblStatus.Size     = New-Object System.Drawing.Size(512, 20)
    $lblStatus.ForeColor = [System.Drawing.Color]::FromArgb(120, 40, 40)

    $btnSave = New-Object System.Windows.Forms.Button
    $btnSave.Text     = '保存'
    $btnSave.Location = New-Object System.Drawing.Point(362, 328)
    $btnSave.Size     = New-Object System.Drawing.Size(84, 30)

    $btnCancel = New-Object System.Windows.Forms.Button
    $btnCancel.Text     = '取消'
    $btnCancel.Location = New-Object System.Drawing.Point(456, 328)
    $btnCancel.Size     = New-Object System.Drawing.Size(84, 30)
    $btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel

    $form.Controls.Add($grpMode); $form.Controls.Add($grpClock); $form.Controls.Add($grpLoc)
    $form.Controls.Add($lblScope); $form.Controls.Add($lblMethod); $form.Controls.Add($cmbMethod)
    $form.Controls.Add($lblMethodHint)
    $form.Controls.Add($lblStatus)
    $form.Controls.Add($btnSave); $form.Controls.Add($btnCancel)
    $form.AcceptButton = $btnSave
    $form.CancelButton = $btnCancel

    # ---------- 城市列表 ----------
    $cities = @(Get-CityList)
    $cmbCity.Items.Add('自定义坐标') | Out-Null
    foreach ($c in $cities) { $cmbCity.Items.Add($c.Name) | Out-Null }
    $cmbCity.SelectedIndex = 0
    foreach ($c in $cities) {
        if ([math]::Abs($c.Latitude - [double]$cfg.Latitude) -lt 0.01 -and
            [math]::Abs($c.Longitude - [double]$cfg.Longitude) -lt 0.01) {
            $cmbCity.SelectedItem = $c.Name
            break
        }
    }

    $showSunTimes = {
        try {
            $lat = [double]$txtLat.Text
            $lon = [double]$txtLon.Text
            $t = Get-SolarTimes -Date (Get-Date) -Latitude $lat -Longitude $lon
            if ($t.Polar) {
                $lblSun.Text = '该坐标今天没有日出或日落（极昼/极夜），日出日落模式将回退到固定时间。'
                $lblSun.ForeColor = [System.Drawing.Color]::FromArgb(160, 90, 0)
            } else {
                $lblSun.Text = "今日：日出 $($t.Sunrise.ToString('HH:mm'))，日落 $($t.Sunset.ToString('HH:mm'))`r`n也就是 $($t.Sunrise.ToString('HH:mm')) 转浅色、$($t.Sunset.ToString('HH:mm')) 转深色。"
                $lblSun.ForeColor = [System.Drawing.Color]::FromArgb(20, 100, 45)
            }
        } catch {
            $lblSun.Text = '坐标格式不正确，无法计算日出日落。'
            $lblSun.ForeColor = [System.Drawing.Color]::FromArgb(160, 0, 0)
        }
    }

    $cmbCity.add_SelectedIndexChanged({
        if ($cmbCity.SelectedIndex -le 0) { return }
        $pick = $cities[$cmbCity.SelectedIndex - 1]
        $txtLat.Text = ('{0:0.####}' -f [double]$pick.Latitude)
        $txtLon.Text = ('{0:0.####}' -f [double]$pick.Longitude)
        & $showSunTimes
    })
    $txtLat.add_Leave($showSunTimes)
    $txtLon.add_Leave($showSunTimes)

    if ($cfg.AutoSource -eq 'Sun') { $rbSun.Checked = $true } else { $rbClock.Checked = $true }
    & $showSunTimes

    # ---------- 保存 ----------
    $btnSave.add_Click({
        $startText = $txtStart.Text.Trim()
        $endText   = $txtEnd.Text.Trim()
        foreach ($pair in @(@($startText, '进入深色'), @($endText, '回到浅色'))) {
            $parsed = $false
            foreach ($fmt in @('hh\:mm', 'h\:mm')) {
                $ts = [timespan]::Zero
                if ([timespan]::TryParseExact($pair[0], $fmt, $null, [System.Globalization.TimeSpanStyles]::None, [ref]$ts)) { $parsed = $true; break }
            }
            if (-not $parsed) {
                $lblStatus.Text = "时间格式错误：$($pair[1]) 需要写成 HH:mm，例如 19:00"
                return
            }
        }
        $lat = 0.0; $lon = 0.0
        if (-not [double]::TryParse($txtLat.Text, [ref]$lat) -or $lat -lt -90 -or $lat -gt 90) {
            $lblStatus.Text = '纬度需要是 -90 ~ 90 之间的数字'
            return
        }
        if (-not [double]::TryParse($txtLon.Text, [ref]$lon) -or $lon -lt -180 -or $lon -gt 180) {
            $lblStatus.Text = '经度需要是 -180 ~ 180 之间的数字'
            return
        }

        $newCfg = Read-ThemeConfig
        $newCfg.NightStart       = $startText
        $newCfg.NightEnd         = $endText
        $newCfg.City             = [string]$cmbCity.SelectedItem
        $newCfg.Latitude         = $lat
        $newCfg.Longitude        = $lon
        $newCfg.SwitchMethod     = 'Auto'
        if ($cmbMethod.SelectedIndex -eq 1) { $newCfg.SwitchMethod = 'ApiOnly' }
        if ($cmbMethod.SelectedIndex -eq 2) { $newCfg.SwitchMethod = 'CompatOnly' }
        if ($newCfg.SwitchMethod -ne $cfg.SwitchMethod) { $newCfg.ApiUsable = $null }
        $newCfg.AutoSource       = 'Clock'
        if ($rbSun.Checked) { $newCfg.AutoSource = 'Sun' }
        if (-not (Save-ThemeConfig $newCfg)) {
            $lblStatus.Text = '设置无法写入这个文件夹（可能没有写权限），请把整个工具文件夹放到「文档」或「桌面」等可写的位置。'
            return
        }

        if ($newCfg.Mode -eq 'Auto') {
            Apply-AutoSwitch -Force
        } else {
            Invoke-ThemeSet -Mode $newCfg.Mode -Config $newCfg
        }
        Update-TrayState
        $form.Close()
    })

    # 自检：真触发一遍各控件的事件处理函数，确认它们都能读到窗口里的控件
    if ($TestMode) {
        Write-Host "日出日落文案   : $($lblSun.Text -replace "`r`n", ' / ')"
        $cmbCity.SelectedIndex = 3          # 触发“选择城市”事件
        Write-Host "选择城市后坐标 : $($txtLat.Text), $($txtLon.Text)"
        $keepStart = $txtStart.Text
        $txtStart.Text = 'xx'               # 故意写错时间，让保存处理函数走校验分支后返回（不会保存、不会切换主题）
        # 走真正的按钮 Click 事件通道（PerformClick 要求控件可见，自检时窗口没显示，所以直接用反射触发）
        $onClick = $btnSave.GetType().GetMethod('OnClick', [System.Reflection.BindingFlags]'NonPublic,Instance')
        $onClick.Invoke($btnSave, @([System.EventArgs]::Empty)) | Out-Null
        Write-Host "保存处理函数   : $($lblStatus.Text)"
        $txtStart.Text = $keepStart
        $lblStatus.Text = ''
    }

    if ($BuildOnly) { return $form }
    try { $null = $form.ShowDialog() } finally { $form.Dispose() }
}

function Show-About {
    $cfg = Read-ThemeConfig
    $modeText = "自动（$($cfg.AutoSource)）"
    if ($cfg.Mode -eq 'Dark')  { $modeText = '手动 · 深色' }
    if ($cfg.Mode -eq 'Light') { $modeText = '手动 · 浅色' }

    $night = Get-NightWindow -Config $cfg
    $msg = @"
深色 / 浅色主题切换器（v$script:TC_Version）

当前模式：$modeText
当前主题：$(Get-CurrentTheme)
夜间时段：$($night.Start.ToString('MM-dd HH:mm')) → $($night.End.ToString('MM-dd HH:mm'))

用法：
  · 左键单击托盘图标 — 立刻在深色 / 浅色之间切换
  · 右键单击托盘图标 — 选择模式、打开设置
  · 选择“深色”或“浅色”会暂停自动切换
  · 选择“自动”后，即使关闭设置窗口也会继续在后台按点切换

说明：本工具不安装任何东西、不需要管理员权限，也不会自己读写注册表
      （切换动作走 Windows 自己的主题接口）。自动切换需要本程序保持运行。

日志文件：theme.log（与脚本同目录）
"@
    [System.Windows.Forms.MessageBox]::Show($msg, '关于', 'OK', 'Information') | Out-Null
}

function Exit-App {
    try { if ($null -ne $script:Timer) { $script:Timer.Stop() } } catch { }
    try { if ($null -ne $script:Tray) { $script:Tray.Visible = $false; $script:Tray.Dispose() } } catch { }
    Write-TCLog '切换器已退出'
    try { if ($null -ne $script:Context) { $script:Context.ExitThread() } } catch { }
}

# --------------------------------------------------------------------------
# 托盘菜单
# --------------------------------------------------------------------------
function Update-TrayState {
    $cfg = Read-ThemeConfig
    $current = Get-CurrentTheme
    $currentLabel = '浅色'
    if ($current -eq 'Dark') { $currentLabel = '深色' }

    if ($cfg.Mode -eq 'Auto') {
        $night = Get-NightWindow -Config $cfg
        $srcLabel = '日出日落'
        if ($night.Source -eq 'Clock') { $srcLabel = '固定时间' }
        $script:miHeader.Text = "当前：$currentLabel ｜ 自动 · $srcLabel ｜ 下次切换 $($night.Next.ToString('HH:mm'))"
        $tip = "深色浅色切换器｜自动($srcLabel)｜当前$currentLabel｜$($night.Next.ToString('HH:mm'))切换"
    } else {
        $script:miHeader.Text = "当前：$currentLabel ｜ 手动模式（自动切换已暂停）"
        $tip = "深色浅色切换器｜手动｜当前$currentLabel｜单击切换"
    }
    if ($tip.Length -gt 60) { $tip = $tip.Substring(0, 60) }
    try { $script:Tray.Text = $tip } catch { }

    $script:miDark.Checked       = ($cfg.Mode -eq 'Dark')
    $script:miLight.Checked      = ($cfg.Mode -eq 'Light')
    $script:miAutoClock.Checked  = ($cfg.Mode -eq 'Auto' -and $cfg.AutoSource -eq 'Clock')
    $script:miAutoSun.Checked    = ($cfg.Mode -eq 'Auto' -and $cfg.AutoSource -eq 'Sun')

    $iconKind = 'light'
    if ($current -eq 'Dark') { $iconKind = 'dark' }
    if ($script:IconKind -ne $iconKind) {
        $script:IconKind = $iconKind
        try { $script:Tray.Icon = Get-AppIcon -Kind $iconKind } catch { }
    }
}

function Toggle-Theme {
    if ((Get-CurrentTheme) -eq 'Dark') { Set-AppTheme -Mode 'Light' } else { Set-AppTheme -Mode 'Dark' }
}

function New-TrayMenu {
    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    $menu.ShowImageMargin = $false

    $miHeader = New-Object System.Windows.Forms.ToolStripMenuItem('状态')
    $miHeader.Enabled = $false

    $miDark      = New-Object System.Windows.Forms.ToolStripMenuItem('深色')
    $miLight     = New-Object System.Windows.Forms.ToolStripMenuItem('浅色')
    $miAutoSun   = New-Object System.Windows.Forms.ToolStripMenuItem('自动 · 按日出日落')
    $miAutoClock = New-Object System.Windows.Forms.ToolStripMenuItem('自动 · 按固定时间')
    $miSettings  = New-Object System.Windows.Forms.ToolStripMenuItem('设置…')
    $miColors    = New-Object System.Windows.Forms.ToolStripMenuItem('打开 Windows 颜色设置')
    $miLog       = New-Object System.Windows.Forms.ToolStripMenuItem('查看运行日志')
    $miAbout     = New-Object System.Windows.Forms.ToolStripMenuItem('关于')
    $miExit      = New-Object System.Windows.Forms.ToolStripMenuItem('退出')

    $miDark.add_Click({ Set-AppTheme -Mode 'Dark' })
    $miLight.add_Click({ Set-AppTheme -Mode 'Light' })
    $miAutoSun.add_Click({ Set-AutoMode -Source 'Sun' })
    $miAutoClock.add_Click({ Set-AutoMode -Source 'Clock' })
    $miSettings.add_Click({ Show-SettingsDialog })
    $miColors.add_Click({ Open-WindowsColorSettings })
    $miLog.add_Click({ Open-LogFile })
    $miAbout.add_Click({ Show-About })
    $miExit.add_Click({ Exit-App })

    foreach ($item in @($miHeader, $miDark, $miLight, $miAutoSun, $miAutoClock, $miSettings,
                        $miColors, $miLog, $miAbout, $miExit)) {
        $menu.Items.Add($item) | Out-Null
    }

    $menu.Items.Insert(1, (New-Object System.Windows.Forms.ToolStripSeparator)) | Out-Null
    $menu.Items.Insert(6, (New-Object System.Windows.Forms.ToolStripSeparator)) | Out-Null
    $menu.Items.Insert(9, (New-Object System.Windows.Forms.ToolStripSeparator)) | Out-Null

    $menu.add_Opening({ Update-TrayState })

    $script:miHeader    = $miHeader
    $script:miDark      = $miDark
    $script:miLight     = $miLight
    $script:miAutoSun   = $miAutoSun
    $script:miAutoClock = $miAutoClock
    return $menu
}

# --------------------------------------------------------------------------
# 启动
# --------------------------------------------------------------------------
Write-TCLog "切换器启动（v$script:TC_Version，PID=$PID，TestMode=$TestMode）"
$script:IconKind = ''

# --------------------------------------------------------------------------
# 单实例检查：已经在运行的话，明确告诉用户去哪里找图标（而不是默默退出）
# --------------------------------------------------------------------------
#
# 用 WaitOne(0) 来判断“是否真的有实例在运行”：
# 只看构造函数返回的 createdNew 会把「别的进程仅仅打开过这个互斥体」误判成已有实例，
# 结果明明没在运行却一直提示“已经在运行”，双击毫无反应。
$script:Mutex = New-Object System.Threading.Mutex($false, 'Local\ThemeSwitcherTray')
$script:MutexHeld = $false
try { $script:MutexHeld = $script:Mutex.WaitOne(0) }
catch { $script:MutexHeld = $true }   # 上一个实例异常退出留下的互斥体，直接接管
if (-not $script:MutexHeld) {
    Write-TCLog '已有一个切换器实例在运行，本次启动退出（并提示用户查看托盘隐藏区）'
    Show-MessageBox -Title '切换器已在运行' -Text (Get-AlreadyRunningText)
    exit 0
}

# 首次运行：先落盘一份默认配置（避免每次启动都弹设置），然后引导用户选择所在城市
$script:FreshInstall = -not (Test-Path -LiteralPath $script:TC_ConfigPath)
if ($script:FreshInstall) { Save-ThemeConfig (Read-ThemeConfig) }

try {
    $script:Tray = New-Object System.Windows.Forms.NotifyIcon
    $script:Tray.Icon = Get-AppIcon -Kind 'split'
    $script:Tray.Text = '深色浅色切换器'
    $script:Tray.ContextMenuStrip = New-TrayMenu
    $script:Tray.add_MouseClick({
        param($sender, $e)
        if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) { Toggle-Theme }
    })
    $script:Tray.Visible = $true
    Write-TCLog '托盘图标创建成功'
} catch {
    Write-TCLog "托盘图标创建失败：$($_.Exception.Message)" 'ERROR'
    if (-not $TestMode) { throw }
}

$script:Context = New-Object System.Windows.Forms.ApplicationContext

$script:Timer = New-Object System.Windows.Forms.Timer
$script:Timer.Interval = 20000
$script:Timer.add_Tick({ Apply-AutoSwitch })
$script:Timer.Start()

# 与切换面板联动：面板点“详细设置…”时会留下一个标记文件，这里发现后弹出设置窗口
$script:FlagPath = Join-Path $script:Root 'open-settings.flag'
$script:FlagTimer = New-Object System.Windows.Forms.Timer
$script:FlagTimer.Interval = 1000
$script:FlagTimer.add_Tick({
    if (Test-Path -LiteralPath $script:FlagPath) {
        Remove-Item -LiteralPath $script:FlagPath -Force -ErrorAction SilentlyContinue
        Write-TCLog '收到面板请求，打开设置窗口'
        Show-SettingsDialog
    }
})
$script:FlagTimer.Start()

Update-TrayState
if (-not $TestMode) { Apply-AutoSwitch -Force }

if ($ShowSettings -and -not $TestMode) {
    Write-TCLog '启动参数要求打开设置窗口'
    Show-SettingsDialog
} elseif ($script:FreshInstall -and -not $TestMode) {
    Write-TCLog '首次运行，打开设置窗口引导选择城市'
    Show-Toast -Title '首次使用' -Text '请选择你所在的城市，日出日落自动切换会更准确。'
    Show-SettingsDialog
} elseif (-not (Read-ThemeConfig).TrayHintShown) {
    # 从第二次启动开始，明确告诉用户图标藏在托盘隐藏区（只提示一次）
    Write-TCLog '提示用户：图标在任务栏隐藏图标区'
    Show-MessageBox -Title '切换器已启动' -Text (Get-TrayHintText)
    if (-not $TestMode) {
        $hintCfg = Read-ThemeConfig
        $hintCfg.TrayHintShown = $true
        Save-ThemeConfig $hintCfg
    }
}

if ($TestMode) {
    Write-Host '--- ThemeTray 自检 ---'
    $cfg = Read-ThemeConfig
    Write-Host "版本           : v$script:TC_Version"
    Write-Host "配置文件       : $script:TC_ConfigPath"
    Write-Host "模式           : $($cfg.Mode) / $($cfg.AutoSource)"
    Write-Host "坐标           : $($cfg.City) $($cfg.Latitude),$($cfg.Longitude)"
    Write-Host "当前主题       : $(Get-CurrentTheme)"
    $night = Get-NightWindow -Config $cfg
    Write-Host "夜间判定       : InWindow=$($night.InWindow) 源=$($night.Source)"
    Write-Host "夜间时段       : $($night.Start.ToString('yyyy-MM-dd HH:mm')) → $($night.End.ToString('yyyy-MM-dd HH:mm'))"
    Write-Host "下次切换       : $($night.Next.ToString('yyyy-MM-dd HH:mm'))"
    Write-Host "菜单项数量     : $($script:Tray.ContextMenuStrip.Items.Count)"
    Write-Host "托盘是否可见   : $($script:Tray.Visible)"
    Write-Host "切换方式       : $($cfg.SwitchMethod)（接口探测结果 ApiUsable=$($cfg.ApiUsable)）"
    try {
        $testForm = Show-SettingsDialog -BuildOnly
        Write-Host "设置窗口控件数 : $($testForm.Controls.Count)"
        $testForm.Dispose()
    } catch {
        Write-Host "设置窗口构建失败: $($_.Exception.Message)"
    }
    try {
        $keepLight = (Get-CurrentTheme) -eq 'Light'
        [TC.Ux]::SetAppsUseLightTheme($keepLight) | Out-Null
        Write-Host '主题接口调用   : 成功（未改变当前主题）'
    } catch {
        Write-Host "主题接口调用失败: $($_.Exception.Message)"
    }
    Write-Host '--- 两个提示窗口的内容（自检只打印，不弹窗）---'
    Show-MessageBox -Title '测试：切换器已启动' -Text (Get-TrayHintText)
    Show-MessageBox -Title '测试：切换器已在运行' -Text (Get-AlreadyRunningText)
    Write-Host '--- 自检结束 ---'

    $script:TestTimer = New-Object System.Windows.Forms.Timer
    $script:TestTimer.Interval = [math]::Max(1, $TestSeconds) * 1000
    $script:TestTimer.add_Tick({ $script:TestTimer.Stop(); Write-Host '自检计时结束，退出。'; Exit-App })
    $script:TestTimer.Start()
}

[System.Windows.Forms.Application]::Run($script:Context)
Write-TCLog '消息循环结束'
