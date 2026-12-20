@echo off
chcp 936 >nul 2>&1
rem 悠悠下载器 · 一键启动入口（双击即可：后台服务 + 托盘 + 打开控制面板）
cd /d "%~dp0"
start "" "%SystemRoot%\System32\wscript.exe" //nologo "%~dp0程序\launch.vbs" %*
exit /b 0