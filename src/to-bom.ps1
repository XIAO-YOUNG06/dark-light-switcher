# 把目录下所有 .ps1 转成「UTF-8 带 BOM」，否则 Windows PowerShell 5.1 会按 ANSI 解析导致中文乱码
param([string]$Path = $PSScriptRoot)

$enc = New-Object System.Text.UTF8Encoding($true)
Get-ChildItem -LiteralPath $Path -Filter '*.ps1' -File | ForEach-Object {
    $text = [System.IO.File]::ReadAllText($_.FullName, [System.Text.Encoding]::UTF8)
    [System.IO.File]::WriteAllText($_.FullName, $text, $enc)
    Write-Host "已转换: $($_.Name)"
}
