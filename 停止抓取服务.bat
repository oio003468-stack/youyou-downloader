@echo off
cd /d "%~dp0"
title Stop Sniffer Server
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%PS%" set "PS=powershell.exe"
echo Looking for the sniffer service...
"%PS%" -NoProfile -ExecutionPolicy Bypass -Command "$p = Get-CimInstance Win32_Process -Filter \"Name='powershell.exe'\" | Where-Object { $_.CommandLine -like '*sniff_server.ps1*' }; if ($p) { foreach ($x in $p) { Stop-Process -Id $x.ProcessId -Force -ErrorAction SilentlyContinue; Write-Host ('stopped pid ' + $x.ProcessId) } } else { Write-Host 'no running sniffer service.' }"
"%SystemRoot%\System32\ping.exe" -n 3 127.0.0.1 >nul
