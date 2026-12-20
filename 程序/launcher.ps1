param(
    [ValidateSet('start', 'tray', 'stop', 'stopquiet', 'restart', 'status', 'open')]
    [string]$Action = 'start'
)

# 悠悠下载器 · 一键启动器
#   start   : 后台启动抓取服务（无黑窗口）→ 托盘图标 → 打开控制面板   ← 默认，桌面图标调这个
#   tray    : 只启动服务 + 托盘，不弹页面（开机自启用）
#   stop    : 停止服务并退出托盘
#   restart : 重启服务
#   status  : 在控制台里看运行状态

$ErrorActionPreference = 'SilentlyContinue'
$scriptDir = $PSScriptRoot
if (-not $scriptDir) { $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
$root = Split-Path -Parent $scriptDir

$cfgPath = Join-Path $root '配置\config.json'
$port = 18632
try {
    if (Test-Path -LiteralPath $cfgPath) {
        $cfg = [System.IO.File]::ReadAllText($cfgPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        if ($cfg.Port) { $port = [int]$cfg.Port }
    }
} catch { }
$base = 'http://127.0.0.1:' + $port

$serverScript = Join-Path $scriptDir 'sniff_server.ps1'
$trayScript = Join-Path $scriptDir 'tray.ps1'
$psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
if (-not (Test-Path -LiteralPath $psExe)) { $psExe = 'powershell.exe' }

function Show-Msg([string]$text, [string]$icon = 'Information') {
    try {
        Add-Type -AssemblyName System.Windows.Forms
        [System.Windows.Forms.MessageBox]::Show($text, '悠悠下载器', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]$icon) | Out-Null
    } catch { }
}

function Test-Service {
    try {
        $r = Invoke-RestMethod -Uri ($base + '/ping') -TimeoutSec 2 -ErrorAction Stop
        if ($r -and $r.ok) { return $true }
    } catch { }
    return $false
}

function Test-Port {
    $c = $null
    try {
        $c = New-Object System.Net.Sockets.TcpClient
        $iar = $c.BeginConnect('127.0.0.1', $port, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne(500)) { $c.Close(); return $false }
        $c.EndConnect($iar)
        $c.Close()
        return $true
    } catch {
        if ($c) { try { $c.Close() } catch { } }
        return $false
    }
}

function Start-ServiceHidden {
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $serverScript + '"'))
    Start-Process -FilePath $psExe -ArgumentList $a -WorkingDirectory $root -WindowStyle Hidden
}

function Wait-Service([int]$seconds = 25) {
    $deadline = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $deadline) {
        if (Test-Service) { return $true }
        Start-Sleep -Milliseconds 400
    }
    return $false
}

function Start-Core {
    if (Test-Service) { return $true }
    if (Test-Port) {
        Show-Msg ("端口 " + $port + " 已被其他程序占用，抓取服务起不来。`n`n请先关闭占用该端口的程序（或运行「停止抓取服务.bat」）再重试。") 'Warning'
        return $false
    }
    $missing = @()
    $need = @(
        @{ n = 'sniff_server.ps1'; p = $serverScript },
        @{ n = 'N_m3u8DL-RE.exe'; p = (Join-Path $root '工具\N_m3u8DL-RE.exe') },
        @{ n = 'ffmpeg.exe'; p = (Join-Path $root '工具\ffmpeg.exe') }
    )
    foreach ($it in $need) {
        if (-not (Test-Path -LiteralPath $it.p)) { $missing += $it.n }
    }
    if ($missing.Count -gt 0) {
        Show-Msg ("缺少必要文件：" + ($missing -join '、') + "`n`n请确认「悠悠下载器」整个文件夹是完整的。") 'Error'
        return $false
    }
    Start-ServiceHidden
    if (-not (Wait-Service 25)) {
        Show-Msg "抓取服务启动失败。`n`n请双击「备用入口\抓取服务.bat」，看黑窗口里的报错信息。" 'Error'
        return $false
    }
    return $true
}

function Test-TrayRunning {
    $p = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*tray.ps1*' }
    return [bool]$p
}

function Start-Tray {
    if (Test-TrayRunning) { return }
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-STA', '-File', ('"' + $trayScript + '"'))
    Start-Process -FilePath $psExe -ArgumentList $a -WorkingDirectory $root -WindowStyle Hidden
}

function Find-Chrome {
    $c = @(
        (Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Google\Chrome\Application\chrome.exe'),
        (Join-Path $env:LOCALAPPDATA 'Google\Chrome\Application\chrome.exe')
    )
    foreach ($p in $c) { if ($p -and (Test-Path -LiteralPath $p)) { return $p } }
    return ''
}

# 读 Chrome「上次使用的配置文件」，带 --profile-directory 打开就不会弹出"谁在使用 Chrome"选择框
function Get-ChromeProfile {
    try {
        $ls = Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data\Local State'
        if (Test-Path -LiteralPath $ls) {
            $j = [System.IO.File]::ReadAllText($ls, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
            if ($j.profile -and $j.profile.last_used) { return [string]$j.profile.last_used }
        }
    } catch { }
    return ''
}
function Open-ChromeUrl([string]$chrome, [string]$url) {
    $prof = Get-ChromeProfile
    if ($prof) { Start-Process -FilePath $chrome -ArgumentList ('--profile-directory="' + $prof + '" "' + $url + '"') }
    else { Start-Process -FilePath $chrome -ArgumentList ('"' + $url + '"') }
}

function Open-Panel {
    $url = $base + '/'
    $chrome = Find-Chrome
    # 插件还没装：把插件路径放进剪贴板方便粘贴，面板里会显示安装引导（Chrome 不允许命令行直接打开 chrome://extensions，所以要用户自己进地址栏）
    try {
        $st = Invoke-RestMethod -Uri ($base + '/plugin-status') -TimeoutSec 10
        if ($st -and -not $st.installed) {
            $pluginPath = [string]$st.pluginPath
            if ($pluginPath) { Set-Clipboard -Value $pluginPath }
        }
    } catch { }
    try {
        if ($chrome) { Open-ChromeUrl $chrome $url }
        else { Start-Process $url }
    } catch { }
}

function Stop-Core {
    try { Invoke-RestMethod -Uri ($base + '/quit') -Method Post -TimeoutSec 2 | Out-Null } catch { }
    Start-Sleep -Milliseconds 700
    $procs = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*sniff_server.ps1*' -or $_.CommandLine -like '*tray.ps1*' }
    foreach ($x in $procs) { Stop-Process -Id $x.ProcessId -Force -ErrorAction SilentlyContinue }
    # 没收干净的下载内核也一起收掉（只动本目录里的）
    foreach ($n in @('N_m3u8DL-RE', 'yt-dlp', 'gallery-dl')) {
        try {
            Get-Process -Name $n -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase) } | Stop-Process -Force -ErrorAction SilentlyContinue
        } catch { }
    }
}

switch ($Action) {
    'start' {
        if (Start-Core) { Start-Tray; Open-Panel }
    }
    'open' {
        if (Start-Core) { Start-Tray; Open-Panel }
    }
    'tray' {
        if (Start-Core) { Start-Tray }
    }
    'stop' {
        Stop-Core
        Show-Msg '悠悠下载器已停止（后台下载服务和托盘图标都已关闭）。'
    }
    'stopquiet' {
        Stop-Core
    }
    'restart' {
        Stop-Core
        Start-Sleep -Milliseconds 600
        if (Start-Core) { Start-Tray; Open-Panel }
    }
    'status' {
        if (Test-Service) {
            $p = Invoke-RestMethod -Uri ($base + '/ping') -TimeoutSec 2
            Write-Output ('运行中  ' + $base + '  下载目录: ' + $p.dir)
        } else {
            Write-Output '未运行（双击「启动.cmd」或桌面「悠悠下载器」图标即可启动）'
        }
    }
}