@echo off
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\图形界面.ps1" -ScanOnce
echo.
pause
