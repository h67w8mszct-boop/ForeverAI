@echo off
rem Run once after putting the ForeverCrit folder into Interface\AddOns.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Helper\install.ps1"
echo.
pause
