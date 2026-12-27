@echo off
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0运行UI冒烟测试.ps1" -Full %*
echo.
pause
