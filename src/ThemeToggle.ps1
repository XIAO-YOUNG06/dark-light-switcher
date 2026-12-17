<#
    ThemeToggle.ps1 — 命令行 / 快捷方式用的快速切换

    用法：
      ThemeToggle.ps1                 在深色 / 浅色之间切换
      ThemeToggle.ps1 -Mode Dark      切换为深色（并暂停自动切换）
      ThemeToggle.ps1 -Mode Light     切换为浅色（并暂停自动切换）
      ThemeToggle.ps1 -Mode Auto      恢复自动切换（按配置的时间 / 日出日落）
      ThemeToggle.ps1 -Mode Status    只打印当前状态，不做修改
#>

#Requires -Version 5.1
param(
    [ValidateSet('Toggle', 'Dark', 'Light', 'Auto', 'Status')][string]$Mode = 'Toggle'
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ThemeCore.ps1')

function Show-Status {
    $cfg = Read-ThemeConfig
    $night = Get-NightWindow -Config $cfg
    $srcLabel = '日出日落'
    if ($night.Source -eq 'Clock') { $srcLabel = '固定时间' }
    Write-Host "当前主题 : $(Get-CurrentTheme)"
    Write-Host "配置模式 : $($cfg.Mode)（自动方式：$($cfg.AutoSource)）"
    Write-Host "夜间时段 : $($night.Start.ToString('MM-dd HH:mm')) → $($night.End.ToString('MM-dd HH:mm'))（$srcLabel）"
    Write-Host "下次切换 : $($night.Next.ToString('MM-dd HH:mm'))"
    Write-Host "切换方式 : $($cfg.SwitchMethod)（Windows 接口探测结果：$(if ($null -eq $cfg.ApiUsable) { '未知' } elseif ($cfg.ApiUsable) { '可用' } else { '不可用' })）"
}

switch ($Mode) {
    'Status' {
        Show-Status
    }
    'Dark' {
        $cfg = Read-ThemeConfig
        $cfg.Mode = 'Dark'
        Save-ThemeConfig $cfg
        $r = Invoke-ThemeSwitch -Mode 'Dark' -Config $cfg -Persist
        Write-Host "已切换为深色（自动切换已暂停，途径：$(if ($r.Via -eq 'Compat') { '兼容方式' } else { 'Windows 接口' })）"
    }
    'Light' {
        $cfg = Read-ThemeConfig
        $cfg.Mode = 'Light'
        Save-ThemeConfig $cfg
        $r = Invoke-ThemeSwitch -Mode 'Light' -Config $cfg -Persist
        Write-Host "已切换为浅色（自动切换已暂停，途径：$(if ($r.Via -eq 'Compat') { '兼容方式' } else { 'Windows 接口' })）"
    }
    'Auto' {
        $cfg = Read-ThemeConfig
        $cfg.Mode = 'Auto'
        Save-ThemeConfig $cfg
        $night = Get-NightWindow -Config $cfg
        $target = 'Light'
        if ($night.InWindow) { $target = 'Dark' }
        $r = Invoke-ThemeSwitch -Mode $target -Config $cfg -Persist
        Write-Host "已恢复自动切换，当前应为 $target（途径：$(if ($r.Via -eq 'Compat') { '兼容方式' } else { 'Windows 接口' })）"
        Write-Host '提示：自动切换需要托盘程序（ThemeTray.ps1）保持运行；本工具不安装开机启动项。'
    }
    default {
        if ((Get-CurrentTheme) -eq 'Dark') {
            $cfg = Read-ThemeConfig
            $cfg.Mode = 'Light'
            Save-ThemeConfig $cfg
            $r = Invoke-ThemeSwitch -Mode 'Light' -Config $cfg -Persist
            Write-Host "已切换为浅色（自动切换已暂停，途径：$(if ($r.Via -eq 'Compat') { '兼容方式' } else { 'Windows 接口' })）"
        } else {
            $cfg = Read-ThemeConfig
            $cfg.Mode = 'Dark'
            Save-ThemeConfig $cfg
            $r = Invoke-ThemeSwitch -Mode 'Dark' -Config $cfg -Persist
            Write-Host "已切换为深色（自动切换已暂停，途径：$(if ($r.Via -eq 'Compat') { '兼容方式' } else { 'Windows 接口' })）"
        }
    }
}
