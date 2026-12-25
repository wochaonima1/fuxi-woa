@echo off
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0safetest.ps1" -Variant baseline -Apply
echo.
pause
