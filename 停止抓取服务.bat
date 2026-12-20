@echo off
chcp 936 >nul 2>&1
rem 停止悠悠下载器（后台服务 + 托盘）
cd /d "%~dp0"
start "" "%SystemRoot%\System32\wscript.exe" //nologo "%~dp0程序\launch.vbs" stop
exit /b 0