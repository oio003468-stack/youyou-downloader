@echo off
chcp 936 >nul 2>&1
cd /d "%~dp0.."
title M3U8 抓取服务  (端口 18632)
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%PS%" set "PS=powershell.exe"

rem 端口已被占用 = 服务已在运行，避免重复启动失败
"%PS%" -NoProfile -ExecutionPolicy Bypass -Command "try { $c = New-Object System.Net.Sockets.TcpClient; $c.Connect('127.0.0.1', 18632); $c.Close(); exit 0 } catch { exit 1 }"
if "%errorlevel%"=="0" (
    echo   抓取服务已经在运行了（端口 18632），不用重复启动。
    echo   想重启：先双击「停止抓取服务.bat」，再开这个。
    echo.
    ping -n 5 127.0.0.1 >nul
    exit /b 0
)

echo ==================================================
echo      M3U8 抓取服务   端口 18632
echo.
echo    这个窗口保持打开；关掉它就等于停止抓取。
echo    下载进度可在 Chrome 插件设置页里看。
echo ==================================================
echo.
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\程序\sniff_server.ps1"
echo.
echo 服务已停止，按任意键关闭窗口。
pause
