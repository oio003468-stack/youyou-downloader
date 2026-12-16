@echo off
chcp 936 >nul 2>&1
setlocal EnableExtensions
cd /d "%~dp0"
title M3U8 下载器

set "ROOT=%~dp0"
set "PLUGIN=%ROOT%抓取插件"
set "PREFS=%LOCALAPPDATA%\Google\Chrome\User Data\Default\Preferences"

rem ---------- 定位 Chrome ----------
set "CHROME="
if exist "%ProgramFiles%\Google\Chrome\Application\chrome.exe" set "CHROME=%ProgramFiles%\Google\Chrome\Application\chrome.exe"
if not defined CHROME if exist "%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe" set "CHROME=%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe"
if not defined CHROME if exist "%LOCALAPPDATA%\Google\Chrome\Application\chrome.exe" set "CHROME=%LOCALAPPDATA%\Google\Chrome\Application\chrome.exe"

rem ---------- 命令行直达 ----------
if /i "%~1"=="grab"   goto :grab
if /i "%~1"=="manual" goto :manual
if /i "%~1"=="open"   goto :open
if /i "%~1"=="pickdir" goto :pickdir
if /i "%~1"=="plugin" goto :plugin
if /i "%~1"=="ins"    goto :ins
if /i "%~1"=="x"      goto :x
if /i "%~1"=="info"   goto :info

:menu
cls
echo.
echo  ==========================================================
echo                     M3U8  下  载  器
echo  ==========================================================
echo    1. 启动抓取服务        网页视频抓取，日常用这个
echo    2. 手动粘贴链接下载    m3u8 / YouTube / X / INS 都行
echo    3. 打开下载目录
echo    4. 设置下载目录        弹出系统选择框（需先启动服务）
echo    5. 安装 / 修复插件     Chrome 扩展
echo    6. 查看使用说明
echo    7. INS 博主一键下载   主页全部图片 / 视频
echo    8. X 博主一键下载     主页全部图片 / 视频
echo    0. 退出
echo  ==========================================================
echo.
choice /c 123456780 /n /m "     请输入序号 [1-8 / 0]: "
if errorlevel 9 goto :done
if errorlevel 8 goto :x
if errorlevel 7 goto :ins
if errorlevel 6 goto :readme
if errorlevel 5 goto :plugin
if errorlevel 4 goto :pickdir
if errorlevel 3 goto :open
if errorlevel 2 goto :manual
if errorlevel 1 goto :grab
goto :menu

:grab
cls
echo  正在启动抓取服务，新窗口请保持打开状态...
start "" "%ROOT%抓取服务.bat"
exit /b 0

:manual
cls
echo  正在启动手动下载窗口...
start "" "%ROOT%下载视频.bat"
exit /b 0

:open
if not exist "%ROOT%output" md "%ROOT%output" >nul 2>&1
start "" explorer "%ROOT%output"
exit /b 0

:plugin
cls
echo  ==========================================================
echo                 安 装  Chrome  插 件
echo  ==========================================================
if not exist "%PLUGIN%\manifest.json" (
    echo   [错误] 没有找到插件文件夹：
    echo          %PLUGIN%
    echo.
    pause
    exit /b 1
)
if not defined CHROME (
    echo   [错误] 没有找到 Chrome，请手动打开地址：chrome://extensions
    echo.
    pause
    exit /b 1
)
(echo %PLUGIN%)| clip
set "INSTALLED="
if exist "%PREFS%" findstr /i /c:"M3U8" "%PREFS%" >nul 2>&1 && set "INSTALLED=1"

echo   插件路径已复制到剪贴板：
echo      %PLUGIN%
echo.
echo   接下来四步：
echo      1.  打开 Chrome，地址栏输入并回车：  chrome://extensions
echo      2.  打开右上角「开发者模式」
echo      3.  点「加载已解压的扩展程序」
echo      4.  地址栏按 Ctrl+V 粘贴上面的路径，回车，选「选择文件夹」
echo.
if defined INSTALLED echo   [提示] 看起来插件已经装过了，扩展页里若已有可跳过这一步。
echo  ==========================================================
echo   下面会打开 Chrome，进去后按上面四步操作即可。
pause
start "" "%CHROME%"
exit /b 0

:pickdir
cls
echo  正在打开目录选择框（需要抓取服务已启动）...
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "try { $r = Invoke-RestMethod -Uri 'http://127.0.0.1:18632/pickdir' -Method Post -TimeoutSec 300; if ($r.ok) { Write-Host ('下载目录已改为: ' + $r.dir) -ForegroundColor Green } else { Write-Host ('没有改动: ' + $r.error) -ForegroundColor Yellow } } catch { Write-Host '抓取服务没启动，先按 1 启动它。' -ForegroundColor Red }"
echo.
pause
goto :menu

:readme
if exist "%ROOT%使用说明.txt" (
    start "" notepad "%ROOT%使用说明.txt"
) else (
    echo   没有找到 使用说明.txt
    pause
)
exit /b 0

:info
echo ROOT   = %ROOT%
echo PLUGIN = %PLUGIN%
echo CHROME = %CHROME%
echo PREFS  = %PREFS%
exit /b 0

:done
exit /b 0

:x
cls
echo  正在启动 X 博主下载...
start "" "%ROOT%X下载.bat"
exit /b 0

:ins
cls
echo  正在启动 Instagram 博主下载...
start "" "%ROOT%INS下载.bat"
exit /b 0