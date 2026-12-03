@echo off
set "f=%APPDATA%\ForeverAI\noupdate.txt"
if exist "%f%" (
  del "%f%"
  echo Automatic updates of ForeverAI are now ON.
) else (
  if not exist "%APPDATA%\ForeverAI" mkdir "%APPDATA%\ForeverAI"
  echo off> "%f%"
  echo Automatic updates of ForeverAI are now OFF. Run this again to turn them on.
)
echo.
pause
