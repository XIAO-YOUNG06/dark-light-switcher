@echo off
rem Fallback launcher for the panel (in case ThemeSwitcher.exe is blocked by antivirus)
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0ThemePanel.ps1"
