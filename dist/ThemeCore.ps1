<#
    ThemeCore.ps1  —  深色 / 浅色主题切换工具的核心逻辑
    被 ThemeTray.ps1、ThemeToggle.ps1 以点源（dot-source）方式引入。
    兼容 Windows PowerShell 5.1 与 PowerShell 7+。
#>

$ErrorActionPreference = 'Stop'

$Script:TC_Root       = Split-Path -Parent $MyInvocation.MyCommand.Path
$Script:TC_ConfigPath = Join-Path $Script:TC_Root 'config.json'
$Script:TC_LogPath    = Join-Path $Script:TC_Root 'theme.log'
$Script:TC_ThemeKey   = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize'
$Script:TC_LinkName   = '深色浅色自动切换.lnk'
$Script:TC_Version    = '1.5'

# --------------------------------------------------------------------------
# 让系统（任务栏 / 开始菜单 / 资源管理器）立刻响应颜色变化
# --------------------------------------------------------------------------
if (-not ('TC.Native' -as [type])) {
    Add-Type -Namespace TC -Name Native -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode, SetLastError = true)]
public static extern System.IntPtr SendMessageTimeout(System.IntPtr hWnd, uint Msg, System.IntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out System.IntPtr lpdwResult);

public static void BroadcastSettingsChange() {
    System.IntPtr result;
    // WM_SETTINGCHANGE + "ImmersiveColorSet"：让系统重新读取主题颜色
    SendMessageTimeout((System.IntPtr)0xffff, 0x001A, System.IntPtr.Zero, "ImmersiveColorSet", 0x0002, 3000, out result);
    // WM_THEMECHANGED：通知窗口主题已改变
    SendMessageTimeout((System.IntPtr)0xffff, 0x031A, System.IntPtr.Zero, null, 0x0002, 3000, out result);
}
'@
}

# --------------------------------------------------------------------------
# Windows 自己的个性化接口（“设置 → 个性化 → 颜色 → 选择模式”内部调用的就是这两个函数）
# 本工具默认只通过它们切换主题，不自己读写注册表。
# --------------------------------------------------------------------------
if (-not ('TC.Ux' -as [type])) {
    Add-Type -Namespace TC -Name Ux -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("uxtheme.dll", EntryPoint = "#132", SetLastError = true)]
public static extern int SetAppsUseLightTheme([System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.Bool)] bool light);
[System.Runtime.InteropServices.DllImport("uxtheme.dll", EntryPoint = "#135", SetLastError = true)]
public static extern int SetSystemUsesLightTheme([System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.Bool)] bool light);
'@
}

# --------------------------------------------------------------------------
# 日志
# --------------------------------------------------------------------------
function Write-TCLog {
    param([string]$Message, [string]$Level = 'INFO')
    try {
        if ((Test-Path -LiteralPath $Script:TC_LogPath) -and
            ((Get-Item -LiteralPath $Script:TC_LogPath -ErrorAction SilentlyContinue).Length -gt 262144)) {
            Remove-Item -LiteralPath $Script:TC_LogPath -Force -ErrorAction SilentlyContinue
        }
        $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
        Add-Content -LiteralPath $Script:TC_LogPath -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue
    } catch { }
}

# --------------------------------------------------------------------------
# 配置读写
# --------------------------------------------------------------------------
function Get-DefaultThemeConfig {
    [pscustomobject]@{
        Mode             = 'Auto'    # Dark | Light | Auto
        AutoSource       = 'Sun'     # Sun = 按日出日落 | Clock = 按固定时间
        NightStart       = '19:00'   # 固定时间模式下，进入深色的时间
        NightEnd         = '06:00'   # 固定时间模式下，回到浅色的时间
        City             = '上海'
        Latitude         = 31.2304
        Longitude        = 121.4737
        # 说明：切换时「Windows 模式（系统/任务栏）」与「默认应用模式」始终一起切换，不单独设置
        SwitchMethod     = 'Auto'    # Auto = 先试 Windows 接口，没生效自动降级 | ApiOnly = 绝不写注册表 | CompatOnly = 只用兼容方式
        ApiUsable        = $null     # Auto 模式下的探测结果：$true / $false / $null(未知)
        TrayHintShown    = $false    # 是否已经提示过“图标在托盘隐藏区”
    }
}

function Read-ThemeConfig {
    $cfg = Get-DefaultThemeConfig
    if (Test-Path -LiteralPath $Script:TC_ConfigPath) {
        try {
            $raw = Get-Content -LiteralPath $Script:TC_ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($p in @($cfg.PSObject.Properties)) {
                $name = $p.Name
                $found = $raw.PSObject.Properties | Where-Object { $_.Name -eq $name }
                if ($found -and $null -ne $found.Value -and "$($found.Value)" -ne '') {
                    $cfg.$name = $found.Value
                }
            }
        } catch {
            Write-TCLog "配置文件读取失败，使用默认值：$($_.Exception.Message)" 'WARN'
        }
    }
    # 归一化数值类型
    $cfg.Latitude  = [double]$cfg.Latitude
    $cfg.Longitude = [double]$cfg.Longitude
    if ($cfg.SwitchMethod -notin @('Auto', 'ApiOnly', 'CompatOnly')) { $cfg.SwitchMethod = 'Auto' }
    if ($cfg.Mode -notin @('Dark', 'Light', 'Auto')) { $cfg.Mode = 'Auto' }
    if ($cfg.AutoSource -notin @('Sun', 'Clock'))   { $cfg.AutoSource = 'Sun' }
    return $cfg
}

function Save-ThemeConfig {
    param($Config)
    try {
        $json = $Config | ConvertTo-Json -Depth 5
        Set-Content -LiteralPath $Script:TC_ConfigPath -Value $json -Encoding UTF8
        Write-TCLog "已保存配置：Mode=$($Config.Mode) Source=$($Config.AutoSource) 深色时段=$($Config.NightStart)-$($Config.NightEnd) 城市=$($Config.City)($($Config.Latitude),$($Config.Longitude))"
        return $true
    } catch {
        Write-TCLog "配置保存失败：$($_.Exception.Message)" 'ERROR'
        return $false
    }
}

# --------------------------------------------------------------------------
# 主题读取 / 设置
# --------------------------------------------------------------------------
function Get-CurrentTheme {
    <# 返回当前主题 Dark 或 Light。只读取，不修改。 #>
    $value = $null
    try {
        $value = (Get-ItemProperty -Path $Script:TC_ThemeKey -Name 'AppsUseLightTheme' -ErrorAction Stop).AppsUseLightTheme
    } catch { $value = $null }
    if ($null -eq $value) { return 'Light' }
    if ([int]$value -eq 0) { return 'Dark' }
    return 'Light'
}

function Set-WindowsTheme {
    <#
        立即把 Windows 切换到指定主题。
        -Via Api    ：调用 Windows 自己的个性化接口（不动注册表）
        -Via Compat ：写入当前用户保存这个设置的那一个值（与点一下设置里的开关等价）
        返回 $true 表示调用没有报错。
    #>
    param(
        [Parameter(Mandatory = $true)][ValidateSet('Dark', 'Light')][string]$Mode,
        [ValidateSet('Api', 'Compat')][string]$Via = 'Api',
        [switch]$Quiet
    )

    try {
        $wantLight = ($Mode -eq 'Light')

        # 1) Windows 自己的接口
        if ($Via -eq 'Api') {
            [TC.Ux]::SetAppsUseLightTheme($wantLight) | Out-Null
            [TC.Ux]::SetSystemUsesLightTheme($wantLight) | Out-Null
        }

        # 2) 兼容方式（等价于点设置里的开关）
        if ($Via -eq 'Compat') {
            if (-not (Test-Path -LiteralPath $Script:TC_ThemeKey)) { New-Item -Path $Script:TC_ThemeKey -Force | Out-Null }
            $lightValue = 0
            if ($wantLight) { $lightValue = 1 }
            Set-ItemProperty -Path $Script:TC_ThemeKey -Name 'AppsUseLightTheme' -Value $lightValue -Type DWord
            Set-ItemProperty -Path $Script:TC_ThemeKey -Name 'SystemUsesLightTheme' -Value $lightValue -Type DWord
        }

        # 3) 通知系统刷新界面
        [TC.Native]::BroadcastSettingsChange()

        if (-not $Quiet) {
            $label = '深色'
            if ($Mode -eq 'Light') { $label = '浅色' }
            $viaLabel = 'Windows 接口'
            if ($Via -eq 'Compat') { $viaLabel = '兼容方式' }
            Write-TCLog "已设置主题：$label（$viaLabel，Windows 模式与默认应用模式一并切换）"
        }
        return $true
    } catch {
        Write-TCLog "设置主题失败：$($_.Exception.Message)" 'ERROR'
        return $false
    }
}

function Test-ThemeApplied {
    <# 复查主题是否真的切过去了（只读）。某些系统上 Windows 接口可能不生效，这里用来给出提示。#>
    param([Parameter(Mandatory = $true)][ValidateSet('Dark', 'Light')][string]$Mode)
    return ((Get-CurrentTheme) -eq $Mode)
}

function Get-SwitchPlan {
    <# 根据配置决定这次用哪种方式切换 #>
    param($Config)
    if ($Config.SwitchMethod -eq 'CompatOnly') { return 'Compat' }
    if ($Config.SwitchMethod -eq 'ApiOnly')    { return 'Api' }
    if ($Config.ApiUsable -eq $false)          { return 'Compat' }
    return 'Api'
}

function Invoke-ThemeSwitch {
    <#
        切换主题，并自动处理“Windows 接口在这台系统上不生效”的情况。

        返回对象：
          Ok       : 是否确实切过去了
          Via      : 实际生效的途径（Api / Compat）
          FellBack : 是否因为接口无效而自动降级
          Before   : 切换前的主题
    #>
    param(
        [Parameter(Mandatory = $true)][ValidateSet('Dark', 'Light')][string]$Mode,
        $Config,
        [switch]$Persist   # 把探测结果写回配置文件
    )

    $before = Get-CurrentTheme
    $via = Get-SwitchPlan -Config $Config

    Set-WindowsTheme -Mode $Mode -Via $via | Out-Null
    $ok = Test-ThemeApplied -Mode $Mode

    if (-not $ok -and $via -eq 'Api' -and $Config.SwitchMethod -eq 'Auto') {
        Write-TCLog 'Windows 接口调用后主题没有变化，自动改用兼容方式再试一次' 'WARN'
        Set-WindowsTheme -Mode $Mode -Via 'Compat' | Out-Null
        $ok = Test-ThemeApplied -Mode $Mode
        $via = 'Compat'
        $fellBack = $true
        if ($Persist) {
            $Config.ApiUsable = $false
            Save-ThemeConfig $Config
        }
    } else {
        $fellBack = $false
        if ($Persist -and $via -eq 'Api' -and $before -ne $Mode -and $ok -and $Config.ApiUsable -ne $true) {
            $Config.ApiUsable = $true
            Save-ThemeConfig $Config
        }
    }

    return [pscustomobject]@{
        Ok       = $ok
        Via      = $via
        FellBack = $fellBack
        Before   = $before
    }
}

# --------------------------------------------------------------------------
# 日出 / 日落计算（算法来源：Astronomy Answers / SunCalc 的成熟公式）
# --------------------------------------------------------------------------
function Get-CityList {
    $list = @(
        @{ Name = '北京';   Lat = 39.9042;  Lon = 116.4074 }
        @{ Name = '上海';   Lat = 31.2304;  Lon = 121.4737 }
        @{ Name = '广州';   Lat = 23.1291;  Lon = 113.2644 }
        @{ Name = '深圳';   Lat = 22.5431;  Lon = 114.0579 }
        @{ Name = '天津';   Lat = 39.0842;  Lon = 117.2009 }
        @{ Name = '重庆';   Lat = 29.5630;  Lon = 106.5516 }
        @{ Name = '成都';   Lat = 30.5728;  Lon = 104.0668 }
        @{ Name = '杭州';   Lat = 30.2741;  Lon = 120.1551 }
        @{ Name = '南京';   Lat = 32.0603;  Lon = 118.7969 }
        @{ Name = '苏州';   Lat = 31.2989;  Lon = 120.5853 }
        @{ Name = '武汉';   Lat = 30.5928;  Lon = 114.3055 }
        @{ Name = '西安';   Lat = 34.3416;  Lon = 108.9398 }
        @{ Name = '郑州';   Lat = 34.7466;  Lon = 113.6254 }
        @{ Name = '长沙';   Lat = 28.2282;  Lon = 112.9388 }
        @{ Name = '青岛';   Lat = 36.0671;  Lon = 120.3826 }
        @{ Name = '沈阳';   Lat = 41.8057;  Lon = 123.4315 }
        @{ Name = '哈尔滨'; Lat = 45.8038;  Lon = 126.5350 }
        @{ Name = '昆明';   Lat = 24.8801;  Lon = 102.8329 }
        @{ Name = '乌鲁木齐'; Lat = 43.8256; Lon = 87.6168 }
        @{ Name = '拉萨';   Lat = 29.6520;  Lon = 91.1721 }
        @{ Name = '香港';   Lat = 22.3193;  Lon = 114.1694 }
        @{ Name = '台北';   Lat = 25.0330;  Lon = 121.5654 }
        @{ Name = '新加坡'; Lat = 1.3521;   Lon = 103.8198 }
        @{ Name = '东京';   Lat = 35.6762;  Lon = 139.6503 }
        @{ Name = '首尔';   Lat = 37.5665;  Lon = 126.9780 }
        @{ Name = '伦敦';   Lat = 51.5074;  Lon = -0.1278 }
        @{ Name = '巴黎';   Lat = 48.8566;  Lon = 2.3522 }
        @{ Name = '纽约';   Lat = 40.7128;  Lon = -74.0060 }
        @{ Name = '洛杉矶'; Lat = 34.0522;  Lon = -118.2437 }
        @{ Name = '悉尼';   Lat = -33.8688; Lon = 151.2093 }
    )
    foreach ($c in $list) {
        [pscustomobject]@{ Name = $c.Name; Latitude = $c.Lat; Longitude = $c.Lon }
    }
}

function ConvertTo-EpochMs {
    param([datetime]$Utc)
    $epoch = [datetime]::new(1970, 1, 1, 0, 0, 0, [System.DateTimeKind]::Utc)
    return ($Utc.ToUniversalTime() - $epoch).TotalMilliseconds
}

function ConvertFrom-Julian {
    param([double]$Julian)
    $epoch = [datetime]::new(1970, 1, 1, 0, 0, 0, [System.DateTimeKind]::Utc)
    $ms = ($Julian + 0.5 - 2440588.0) * 86400000.0
    return $epoch.AddMilliseconds($ms)
}

function Get-SolarTimes {
    <#
        计算某天的日出 / 日落时间（本地时间）。
        返回对象：Sunrise、Sunset、Polar（$null 表示正常，'Day' / 'Night' 表示极昼 / 极夜）
    #>
    param(
        [datetime]$Date = (Get-Date),
        [double]$Latitude,
        [double]$Longitude
    )

    $rad   = [math]::PI / 180.0
    $J2000 = 2451545.0

    # 取当天本地正午作为参考时刻，避免跨日误差
    $localNoon = [datetime]::new($Date.Year, $Date.Month, $Date.Day, 12, 0, 0, [System.DateTimeKind]::Local)
    $msUtc     = ConvertTo-EpochMs $localNoon
    $julian    = $msUtc / 86400000.0 - 0.5 + 2440588.0
    $d         = $julian - $J2000

    $lw  = -$Longitude * $rad
    $phi = $Latitude * $rad

    $n  = [math]::Round($d - 0.0009 - $lw / (2 * [math]::PI))
    $ds = 0.0009 + (0 + $lw) / (2 * [math]::PI) + $n

    $M = (357.5291 + 0.98560028 * $ds) * $rad
    $L = $M + (1.9148 * [math]::Sin($M) + 0.02 * [math]::Sin(2 * $M) + 0.0003 * [math]::Sin(3 * $M)) * $rad + 102.9372 * $rad + [math]::PI

    $sinDec = [math]::Sin($L) * [math]::Sin(23.4397 * $rad)
    $dec    = [math]::Asin($sinDec)

    $Jnoon = $J2000 + $ds + 0.0053 * [math]::Sin($M) - 0.0069 * [math]::Sin(2 * $L)

    $h0 = -0.833 * $rad
    $cosH = ([math]::Sin($h0) - [math]::Sin($phi) * [math]::Sin($dec)) / ([math]::Cos($phi) * [math]::Cos($dec))

    if ($cosH -gt 1.0 -or $cosH -lt -1.0 -or [double]::IsNaN($cosH)) {
        # 极昼 / 极夜：该纬度当天没有正常的日出日落
        $polar = 'Night'
        if ($cosH -lt -1.0) { $polar = 'Day' }
        return [pscustomobject]@{
            Sunrise = $null
            Sunset  = $null
            Polar   = $polar
        }
    }

    $H    = [math]::Acos($cosH)
    $Jset = $J2000 + (0.0009 + (($H / (2 * [math]::PI)) + $lw / (2 * [math]::PI)) + $n) + 0.0053 * [math]::Sin($M) - 0.0069 * [math]::Sin(2 * $L)
    $Jrise = $Jnoon - ($Jset - $Jnoon)

    return [pscustomobject]@{
        Sunrise = (ConvertFrom-Julian $Jrise).ToLocalTime()
        Sunset  = (ConvertFrom-Julian $Jset).ToLocalTime()
        Polar   = $null
    }
}

function ConvertTo-TimeOfDay {
    param([string]$Text, [string]$Fallback = '19:00')
    $parsed = [timespan]::Zero
    foreach ($fmt in @('hh\:mm', 'h\:mm')) {
        if ([timespan]::TryParseExact($Text, $fmt, $null, [System.Globalization.TimeSpanStyles]::None, [ref]$parsed)) {
            return $parsed
        }
    }
    $parsed = [timespan]::Zero
    if ([timespan]::TryParseExact($Fallback, 'hh\:mm', $null, [System.Globalization.TimeSpanStyles]::None, [ref]$parsed)) {
        return $parsed
    }
    return [timespan]::FromHours(19)
}

function Get-NightWindow {
    <#
        返回当前时刻所处的“夜间时段”：
          InWindow : 现在是否属于夜间（= 应该使用深色）
          Start    : 本段夜间开始时间
          End      : 本段夜间结束时间（= 下一次切回浅色的时间）
          Next     : 下一次切换时间
          Source   : 实际使用的模式
    #>
    param($Config, [datetime]$Now = (Get-Date))

    $source = $Config.AutoSource
    $sunsetToday = $null
    $sunriseToday = $null
    $sunsetYesterday = $null
    $sunriseTomorrow = $null

    if ($source -eq 'Sun') {
        $today = Get-SolarTimes -Date $Now -Latitude $Config.Latitude -Longitude $Config.Longitude
        if ($today.Polar) {
            Write-TCLog "该纬度今天为极昼/极夜（$($today.Polar)），日出日落模式暂用固定时间 19:00-06:00" 'WARN'
            $source = 'Clock'
        } else {
            $sunsetToday     = $today.Sunset
            $sunriseToday    = $today.Sunrise
            $yesterday       = Get-SolarTimes -Date $Now.AddDays(-1) -Latitude $Config.Latitude -Longitude $Config.Longitude
            $tomorrow        = Get-SolarTimes -Date $Now.AddDays(1)  -Latitude $Config.Latitude -Longitude $Config.Longitude
            $sunsetYesterday = $yesterday.Sunset
            $sunriseTomorrow = $tomorrow.Sunrise
        }
    }

    if ($source -eq 'Clock') {
        $startToday = $Now.Date + (ConvertTo-TimeOfDay $Config.NightStart '19:00')
        $endToday   = $Now.Date + (ConvertTo-TimeOfDay $Config.NightEnd   '06:00')
        if ($startToday -le $endToday) {
            $in   = ($Now -ge $startToday) -and ($Now -lt $endToday)
            $next = $startToday
            if ($in) { $next = $endToday }
            elseif ($Now -ge $endToday) { $next = $startToday.AddDays(1) }
            return [pscustomobject]@{ InWindow = $in; Start = $startToday; End = $endToday; Next = $next; Source = 'Clock' }
        }
        if ($Now -ge $startToday) {
            return [pscustomobject]@{ InWindow = $true;  Start = $startToday; End = $endToday.AddDays(1); Next = $endToday.AddDays(1); Source = 'Clock' }
        }
        if ($Now -lt $endToday) {
            return [pscustomobject]@{ InWindow = $true;  Start = $startToday.AddDays(-1); End = $endToday; Next = $endToday; Source = 'Clock' }
        }
        return [pscustomobject]@{ InWindow = $false; Start = $startToday; End = $endToday.AddDays(1); Next = $startToday; Source = 'Clock' }
    }

    # 日出日落模式
    if ($Now -ge $sunsetToday) {
        return [pscustomobject]@{ InWindow = $true;  Start = $sunsetToday; End = $sunriseTomorrow; Next = $sunriseTomorrow; Source = 'Sun' }
    }
    if ($Now -lt $sunriseToday) {
        return [pscustomobject]@{ InWindow = $true;  Start = $sunsetYesterday; End = $sunriseToday; Next = $sunriseToday; Source = 'Sun' }
    }
    return [pscustomobject]@{ InWindow = $false; Start = $sunsetToday; End = $sunriseTomorrow; Next = $sunsetToday; Source = 'Sun' }
}

# --------------------------------------------------------------------------
# 开机自启动（登录时在托盘静默运行）
# --------------------------------------------------------------------------
