<#
    ThemePanel.ps1 — 深色 / 浅色切换小面板（双击桌面快捷方式打开的那个窗口）

    · 两个大按钮：立刻切深色 / 立刻切浅色
    · 下拉框：关闭自动 / 自动·按日出日落 / 自动·按固定时间
    · 详细设置…：打开设置窗口（会交给托盘程序弹出；没在运行就顺手启动它）
    · 面板自己不需要常驻；按点自动切换由托盘程序完成

    -TestMode 只做自检（构建窗口、打印状态）后退出
#>
#Requires -Version 5.1
param(
    [switch]$TestMode,
    [int]$TestSeconds = 2
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

. (Join-Path $PSScriptRoot 'ThemeCore.ps1')

$script:FlagPath  = Join-Path $PSScriptRoot 'open-settings.flag'
$script:IconCache = @{}
$script:Timer     = $null
$script:Form      = $null

function Get-PanelIcon {
    param([string]$Kind = 'split', [int]$Size = 0)
    $key = "$Kind-$Size"
    if ($script:IconCache.ContainsKey($key)) { return $script:IconCache[$key] }
    $name = 'theme.ico'
    if ($Kind -eq 'light') { $name = 'theme-light.ico' }
    if ($Kind -eq 'dark')  { $name = 'theme-dark.ico' }
    $path = Join-Path $PSScriptRoot $name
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

function Test-TrayRunning {
    <# 托盘程序是否在运行（靠它自己的单实例互斥体判断）#>
    try {
        $m = New-Object System.Threading.Mutex($false, 'Local\ThemeSwitcherTray')
        $free = $false
        try { $free = $m.WaitOne(0) } catch { $free = $false }
        if ($free) { $m.ReleaseMutex() }
        $m.Dispose()
        return (-not $free)
    } catch {
        return $false
    }
}

function Start-TrayProcess {
    try {
        Start-Process -FilePath (Join-Path $PSScriptRoot 'ThemeSwitcher.exe') | Out-Null
        Write-TCLog '面板已启动托盘程序'
        return $true
    } catch {
        Write-TCLog "面板启动托盘失败：$($_.Exception.Message)" 'ERROR'
        return $false
    }
}

function Request-SettingsDialog {
    <# 托盘在运行 → 留个标记文件让它弹设置窗口；没运行 → 直接带参数启动它 #>
    if (Test-TrayRunning) {
        try { Set-Content -LiteralPath $script:FlagPath -Value (Get-Date -Format 'HH:mm:ss') -Encoding ASCII } catch { }
        Write-TCLog '面板请求托盘打开设置窗口'
    } else {
        try { Start-Process -FilePath (Join-Path $PSScriptRoot 'ThemeSwitcher.exe') -ArgumentList 'settings' | Out-Null } catch { }
    }
}

function Get-PanelStatus {
    $cfg = Read-ThemeConfig
    $current = Get-CurrentTheme
    $currentLabel = '浅色'
    if ($current -eq 'Dark') { $currentLabel = '深色' }

    $modeLabel = '手动'
    $nextLabel = ''
    if ($cfg.Mode -eq 'Auto') {
        $night = Get-NightWindow -Config $cfg
        $srcLabel = '按日出日落'
        if ($night.Source -eq 'Clock') { $srcLabel = "按固定时间 $($cfg.NightStart)–$($cfg.NightEnd)" }
        $modeLabel = "自动 · $srcLabel"
        # 现在是白天 → 下一次切换发生在日落，切到深色；现在是夜间 → 下一次是日出，切回浅色
        $target = '深色'
        if ($night.InWindow) { $target = '浅色' }
        $when = $night.Next
        $dayWord = $when.ToString('MM-dd')
        if ($when.Date -eq (Get-Date).Date) { $dayWord = '今天' }
        elseif ($when.Date -eq (Get-Date).AddDays(1).Date) { $dayWord = '明天' }
        $nextLabel = "下次切换：$dayWord $($when.ToString('HH:mm')) 转$target"
    } else {
        $nextLabel = '下次切换：无（手动模式）'
    }

    $trayText = '托盘程序：未运行（自动切换需要它，选自动后会自动启动）'
    if (Test-TrayRunning) { $trayText = '托盘程序：正在后台运行 ✓' }

    return [pscustomobject]@{
        Current  = $current
        Status   = "当前：$currentLabel ｜ $modeLabel"
        Next     = $nextLabel
        Tray     = $trayText
        Config   = $cfg
    }
}

# --------------------------------------------------------------------------
# 窗口
# --------------------------------------------------------------------------
$form = New-Object System.Windows.Forms.Form
$script:Form = $form
$form.Text            = '深色 / 浅色切换器'
$form.ClientSize      = New-Object System.Drawing.Size(440, 336)
$form.StartPosition   = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox     = $false
$form.MinimizeBox     = $false
$form.Icon            = Get-PanelIcon -Kind 'split' -Size 32
try { $form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9) } catch { }

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Location = New-Object System.Drawing.Point(20, 16)
$lblStatus.Size     = New-Object System.Drawing.Size(400, 26)
$lblStatus.Font     = New-Object System.Drawing.Font('Microsoft YaHei UI', 11, [System.Drawing.FontStyle]::Bold)

$lblNext = New-Object System.Windows.Forms.Label
$lblNext.Location = New-Object System.Drawing.Point(20, 44)
$lblNext.Size     = New-Object System.Drawing.Size(400, 20)
$lblNext.ForeColor = [System.Drawing.Color]::FromArgb(70, 70, 70)

$line = New-Object System.Windows.Forms.Panel
$line.Location = New-Object System.Drawing.Point(20, 72)
$line.Size     = New-Object System.Drawing.Size(400, 1)
$line.BackColor = [System.Drawing.Color]::FromArgb(200, 200, 200)

$btnDark = New-Object System.Windows.Forms.Button
$btnDark.Text      = '切换到深色'
$btnDark.Location  = New-Object System.Drawing.Point(20, 86)
$btnDark.Size      = New-Object System.Drawing.Size(190, 54)
$btnDark.FlatStyle = 'Flat'
$btnDark.BackColor = [System.Drawing.Color]::FromArgb(40, 44, 62)
$btnDark.ForeColor = [System.Drawing.Color]::White
$btnDark.Font      = New-Object System.Drawing.Font('Microsoft YaHei UI', 10)

$btnLight = New-Object System.Windows.Forms.Button
$btnLight.Text      = '切换到浅色'
$btnLight.Location  = New-Object System.Drawing.Point(230, 86)
$btnLight.Size      = New-Object System.Drawing.Size(190, 54)
$btnLight.FlatStyle = 'Flat'
$btnLight.BackColor = [System.Drawing.Color]::FromArgb(255, 186, 66)
$btnLight.ForeColor = [System.Drawing.Color]::FromArgb(40, 40, 40)
$btnLight.Font      = New-Object System.Drawing.Font('Microsoft YaHei UI', 10)

$lblAuto = New-Object System.Windows.Forms.Label
$lblAuto.Text     = '自动切换'
$lblAuto.Location = New-Object System.Drawing.Point(20, 154)
$lblAuto.AutoSize = $true

$cmbAuto = New-Object System.Windows.Forms.ComboBox
$cmbAuto.DropDownStyle = 'DropDownList'
$cmbAuto.Location = New-Object System.Drawing.Point(20, 178)
$cmbAuto.Size     = New-Object System.Drawing.Size(400, 26)
$cmbAuto.Items.Add('关闭自动（只用上面的按钮手动切换）') | Out-Null
$cmbAuto.Items.Add('自动 · 按日出日落') | Out-Null
$cmbAuto.Items.Add('自动 · 按固定时间（默认 19:00 深色，06:00 浅色）') | Out-Null
$cmbAuto.SelectedIndex = 0

$btnSettings = New-Object System.Windows.Forms.Button
$btnSettings.Text     = '详细设置…'
$btnSettings.Location = New-Object System.Drawing.Point(20, 222)
$btnSettings.Size     = New-Object System.Drawing.Size(128, 30)

$btnColors = New-Object System.Windows.Forms.Button
$btnColors.Text     = '系统颜色设置'
$btnColors.Location = New-Object System.Drawing.Point(156, 222)
$btnColors.Size     = New-Object System.Drawing.Size(128, 30)

$btnTray = New-Object System.Windows.Forms.Button
$btnTray.Text     = '启动托盘常驻'
$btnTray.Location = New-Object System.Drawing.Point(292, 222)
$btnTray.Size     = New-Object System.Drawing.Size(128, 30)

$lblTray = New-Object System.Windows.Forms.Label
$lblTray.Location  = New-Object System.Drawing.Point(20, 260)
$lblTray.Size      = New-Object System.Drawing.Size(400, 20)
$lblTray.ForeColor = [System.Drawing.Color]::FromArgb(70, 70, 70)

$btnClose = New-Object System.Windows.Forms.Button
$btnClose.Text     = '关闭'
$btnClose.Location = New-Object System.Drawing.Point(336, 288)
$btnClose.Size     = New-Object System.Drawing.Size(84, 30)

$lblFoot = New-Object System.Windows.Forms.Label
$lblFoot.Location  = New-Object System.Drawing.Point(20, 288)
$lblFoot.Size      = New-Object System.Drawing.Size(300, 30)
$lblFoot.ForeColor = [System.Drawing.Color]::FromArgb(120, 40, 40)

foreach ($c in @($lblStatus, $lblNext, $line, $btnDark, $btnLight, $lblAuto, $cmbAuto,
                 $btnSettings, $btnColors, $btnTray, $lblTray, $btnClose, $lblFoot)) {
    $form.Controls.Add($c)
}
function Update-Panel {
    $st = Get-PanelStatus
    $lblStatus.Text = $st.Status
    $lblNext.Text   = $st.Next
    $lblTray.Text   = $st.Tray

    $cfg = $st.Config
    $idx = 0
    if ($cfg.Mode -eq 'Auto' -and $cfg.AutoSource -eq 'Sun')   { $idx = 1 }
    if ($cfg.Mode -eq 'Auto' -and $cfg.AutoSource -eq 'Clock') { $idx = 2 }
    if ($cmbAuto.SelectedIndex -ne $idx) {
        # 程序化改选时不要触发“自动切换”处理逻辑
        $script:SuppressAuto = $true
        $cmbAuto.SelectedIndex = $idx
        $script:SuppressAuto = $false
    }

    $btnTray.Enabled = -not (Test-TrayRunning)
    if (-not $btnTray.Enabled) { $btnTray.Text = '托盘运行中 ✓' } else { $btnTray.Text = '启动托盘常驻' }
}

function Set-PanelTheme {
    param([ValidateSet('Dark', 'Light')][string]$Mode)
    $cfg = Read-ThemeConfig
    $cfg.Mode = $Mode
    Save-ThemeConfig $cfg | Out-Null
    $r = Invoke-ThemeSwitch -Mode $Mode -Config $cfg -Persist
    $label = '浅色'
    if ($Mode -eq 'Dark') { $label = '深色' }
    if ($r.Ok) {
        $lblFoot.ForeColor = [System.Drawing.Color]::FromArgb(20, 110, 45)
        $lblFoot.Text = "已切换为$label（自动切换已暂停，可在下面重新开启）"
    } else {
        $lblFoot.ForeColor = [System.Drawing.Color]::FromArgb(160, 0, 0)
        $lblFoot.Text = '切换没有生效：请在「详细设置…」里把切换方式改成「仅兼容方式」'
    }
    Update-Panel
}

$btnDark.add_Click({ Set-PanelTheme -Mode 'Dark' })
$btnLight.add_Click({ Set-PanelTheme -Mode 'Light' })

$cmbAuto.add_SelectedIndexChanged({
    if ($script:SuppressAuto) { return }
    $cfg = Read-ThemeConfig
    switch ($cmbAuto.SelectedIndex) {
        0 {
            if ($cfg.Mode -eq 'Auto') {
                $cfg.Mode = Get-CurrentTheme
                Save-ThemeConfig $cfg | Out-Null
                $lblFoot.ForeColor = [System.Drawing.Color]::FromArgb(70, 70, 70)
                $lblFoot.Text = '已关闭自动切换'
            }
        }
        1 {
            $cfg.Mode = 'Auto'
            $cfg.AutoSource = 'Sun'
            Save-ThemeConfig $cfg | Out-Null
            if (-not (Test-TrayRunning)) { Start-TrayProcess | Out-Null }
            $lblFoot.ForeColor = [System.Drawing.Color]::FromArgb(70, 70, 70)
            $lblFoot.Text = '已开启：按日出日落自动切换'
        }
        2 {
            $cfg.Mode = 'Auto'
            $cfg.AutoSource = 'Clock'
            Save-ThemeConfig $cfg | Out-Null
            if (-not (Test-TrayRunning)) { Start-TrayProcess | Out-Null }
            $lblFoot.ForeColor = [System.Drawing.Color]::FromArgb(70, 70, 70)
            $lblFoot.Text = "已开启：按固定时间自动切换（$($cfg.NightStart) 深色 / $($cfg.NightEnd) 浅色）"
        }
    }
    Update-Panel
})

$btnSettings.add_Click({ Request-SettingsDialog })
$btnColors.add_Click({ try { Start-Process 'ms-settings:colors' } catch { } })
$btnTray.add_Click({
    if (Start-TrayProcess) {
        Start-Sleep -Milliseconds 800
        $lblFoot.ForeColor = [System.Drawing.Color]::FromArgb(20, 110, 45)
        $lblFoot.Text = '托盘程序已启动（图标在任务栏 ^ 隐藏区，退出面板不影响它）'
    } else {
        $lblFoot.ForeColor = [System.Drawing.Color]::FromArgb(160, 0, 0)
        $lblFoot.Text = '启动托盘失败，可双击工具文件夹里的 1-启动切换器.cmd'
    }
    Update-Panel
})
$btnClose.add_Click({ $form.Close() })

$script:Timer = New-Object System.Windows.Forms.Timer
$script:Timer.Interval = 2000
$script:Timer.add_Tick({ Update-Panel })
$script:Timer.Start()

Update-Panel

if ($TestMode) {
    Write-Host '--- ThemePanel 自检 ---'
    Write-Host "版本         : v$script:TC_Version"
    $st = Get-PanelStatus
    Write-Host "状态文字     : $($st.Status)"
    Write-Host "下次切换     : $($st.Next)"
    Write-Host "托盘状态     : $($st.Tray)"
    Write-Host "控件数量     : $($form.Controls.Count)"
    Write-Host "自动下拉项数 : $($cmbAuto.Items.Count)"
    Write-Host "按钮可用     : 深色=$($btnDark.Enabled) 浅色=$($btnLight.Enabled) 设置=$($btnSettings.Enabled)"
    Write-Host '--- 自检结束 ---'
    $form.Dispose()
    exit 0
}

Write-TCLog '打开切换面板'
[System.Windows.Forms.Application]::Run($form) | Out-Null
Write-TCLog '面板已关闭'
