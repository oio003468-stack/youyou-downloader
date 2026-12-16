param([int]$Port = 18632)

# 守护脚本：端口没人监听就把抓取服务拉起来（开机自启 + 定时检查都会调它）
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$server = Join-Path $root 'sniff_server.ps1'
if (-not (Test-Path -LiteralPath $server)) { exit 1 }

# 端口已有人监听 = 服务在跑，直接退出
try {
    $c = New-Object System.Net.Sockets.TcpClient
    $c.Connect('127.0.0.1', $Port)
    $c.Close()
    exit 0
} catch { }

$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
Start-Process -FilePath $ps `
    -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', $server) `
    -WorkingDirectory $root -WindowStyle Hidden
Start-Sleep -Seconds 2
exit 0
