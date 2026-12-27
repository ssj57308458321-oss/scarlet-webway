@echo off
chcp 65001 >nul
title 真红合集整理 - 运行菜单
cd /d "%~dp0"

:menu
cls
echo ==========================================
echo   真红合集整理脚本  (目录: %~dp0)
echo ==========================================
echo   [1] 文件检索     盘点+找待解压包，只读
echo   [2] 启动解压     解包+校验，源包进回收站
echo   [3] 结构归一     修乱码目录名、压平同名嵌套
echo   [4] 启动测试     预演后问你是否实跑
echo  ------------------------------------------
echo   [9] 图形界面     带按钮的窗口版（推荐）
echo   [0] 退出
echo ==========================================
set /p choice=请输入序号后回车:

if "%choice%"=="1" goto t1
if "%choice%"=="2" goto t2
if "%choice%"=="3" goto t3
if "%choice%"=="4" goto t4
if "%choice%"=="9" goto gui
if "%choice%"=="0" goto end
goto menu

:t1
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp01-文件检索.ps1"
goto done

:t2
echo.
echo 即将开始批量解压，按 Ctrl+C 可中止。
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp02-批量解压.ps1" -RemoveArchive -MaxParallel 3
goto done

:t3
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp04-结构归一.ps1"
goto done

:t4
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp03-启动测试.ps1" -WhatIfOnly
echo.
echo 预演结束。要现在正式实跑吗？（约 10 分钟，窗口隐藏不抢前台）
set /p runit=[Y/N]:
if /i not "%runit%"=="Y" goto done
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp03-启动测试.ps1"
goto done

:gui
start "" "%~dp0图形界面.exe"
goto end

:done
echo.
echo 执行结束。产物在 "%~dp0输出\"。
pause
goto menu

:end
exit
