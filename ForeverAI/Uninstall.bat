@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Helper\install.ps1" -Remove
echo.
pause
