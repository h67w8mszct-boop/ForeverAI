@echo off
rem Stops the helper and removes its Windows startup entry.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Helper\install.ps1" -Remove
echo.
pause
