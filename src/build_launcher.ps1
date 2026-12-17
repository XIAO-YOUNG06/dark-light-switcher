# 用 .NET Framework 自带的 C# 编译器把 Launcher.cs 编译成 ThemeSwitcher.exe
$ErrorActionPreference = 'Stop'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path

$csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $csc)) {
    $csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
}
if (-not (Test-Path -LiteralPath $csc)) { throw '找不到 C# 编译器 csc.exe' }

$out  = Join-Path $dir 'ThemeSwitcher.exe'
$src  = Join-Path $dir 'Launcher.cs'
$icon = Join-Path $dir 'theme.ico'

$cscArgs = @('/nologo', '/target:winexe', '/platform:anycpu', '/optimize+',
             ("/out:" + $out), '/reference:System.Windows.Forms.dll', '/reference:System.dll')
if (Test-Path -LiteralPath $icon) { $cscArgs += ("/win32icon:" + $icon) }
$cscArgs += $src

& $csc @cscArgs
if (-not (Test-Path -LiteralPath $out)) { throw '编译失败' }
Write-Host ("已生成 ThemeSwitcher.exe（{0} 字节）" -f (Get-Item -LiteralPath $out).Length)
