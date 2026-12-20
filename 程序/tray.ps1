# 悠悠下载器 · 托盘控制（由 launcher.ps1 在后台拉起，不要单独双击）
$ErrorActionPreference = 'SilentlyContinue'
$scriptDir = $PSScriptRoot
if (-not $scriptDir) { $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
$root = Split-Path -Parent $scriptDir

# 单实例：已经有一个托盘在跑就直接退出
$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\YouYouDownloaderTray', [ref]$createdNew)
if (-not $createdNew) { exit 0 }

$cfgPath = Join-Path $root '配置\config.json'
$port = 18632
try {
    if (Test-Path -LiteralPath $cfgPath) {
        $c = [System.IO.File]::ReadAllText($cfgPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        if ($c.Port) { $port = [int]$c.Port }
    }
} catch { }
$base = 'http://127.0.0.1:' + $port

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$iconPath = Join-Path $root '配置\图标.ico'
$icon = $null
try { if (Test-Path -LiteralPath $iconPath) { $icon = New-Object System.Drawing.Icon($iconPath) } } catch { }
if (-not $icon) { $icon = [System.Drawing.SystemIcons]::Application }

$ni = New-Object System.Windows.Forms.NotifyIcon
$ni.Icon = $icon
$ni.Text = '悠悠下载器 · 启动中…'
$ni.Visible = $true

$menu = New-Object System.Windows.Forms.ContextMenuStrip
$mPanel = $menu.Items.Add('打开控制面板')
$mPanel.Font = New-Object System.Drawing.Font($mPanel.Font, [System.Drawing.FontStyle]::Bold)
$mDir = $menu.Items.Add('打开下载目录')
$mExt = $menu.Items.Add('打开插件设置')
[void]$menu.Items.Add('-')
$mRestart = $menu.Items.Add('重启下载服务')
$mAuto = $menu.Items.Add('开机自动启动（后台托盘）')
[void]$menu.Items.Add('-')
$mQuit = $menu.Items.Add('停止服务并退出')
$ni.ContextMenuStrip = $menu

function Get-Chrome {
    $c = @(
        (Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Google\Chrome\Application\chrome.exe'),
        (Join-Path $env:LOCALAPPDATA 'Google\Chrome\Application\chrome.exe')
    )
    foreach ($p in $c) { if ($p -and (Test-Path -LiteralPath $p)) { return $p } }
    return ''
}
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
function Open-Url([string]$url) {
    $chrome = Get-Chrome
    if ($chrome) {
        $prof = Get-ChromeProfile
        if ($prof) { Start-Process -FilePath $chrome -ArgumentList ('--profile-directory="' + $prof + '" "' + $url + '"') }
        else { Start-Process -FilePath $chrome -ArgumentList ('"' + $url + '"') }
    } else { Start-Process $url }
}
function Get-Ping {
    try { return Invoke-RestMethod -Uri ($base + '/ping') -TimeoutSec 2 } catch { return $null }
}
function Invoke-Launcher([string]$act) {
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $sc = Join-Path $scriptDir 'launcher.ps1'
    Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $sc + '"'), $act) -WindowStyle Hidden
}

# 开机自启（勾选状态 = 启动文件夹里有没有那个快捷方式）
$startupLnk = Join-Path ([Environment]::GetFolderPath('Startup')) '悠悠下载器-后台.lnk'
function Update-AutoItem { $mAuto.Checked = (Test-Path -LiteralPath $startupLnk) }
function Set-AutoStart([bool]$on) {
    if ($on) {
        try {
            $sh = New-Object -ComObject WScript.Shell
            $lnk = $sh.CreateShortcut($startupLnk)
            $lnk.TargetPath = Join-Path $env:SystemRoot 'System32\wscript.exe'
            $lnk.Arguments = '//nologo "' + (Join-Path $scriptDir 'launch.vbs') + '" tray'
            $lnk.WorkingDirectory = $root
            $lnk.IconLocation = (Join-Path $root '配置\图标.ico') + ',0'
            $lnk.Description = '悠悠下载器（开机后后台启动下载服务与托盘）'
            $lnk.Save()
        } catch { }
    } else {
        Remove-Item -LiteralPath $startupLnk -Force -ErrorAction SilentlyContinue
    }
    Update-AutoItem
}
Update-AutoItem

$mPanel.add_Click({ Open-Url ($base + '/') })
$mDir.add_Click({
    $p = Get-Ping
    if ($p -and $p.dir) { try { Start-Process -FilePath $p.dir } catch { } }
    else { Open-Url ($base + '/') }
})
$mExt.add_Click({
    $st = $null
    try { $st = Invoke-RestMethod -Uri ($base + '/plugin-status') -TimeoutSec 10 } catch { }
    if ($st -and $st.installed -and $st.id) {
        Open-Url ('chrome-extension://' + $st.id + '/options.html')
    } else {
        try { $ni.ShowBalloonTip(2500, '悠悠下载器', '还没有检测到浏览器插件，请先在控制面板里按步骤安装一次。', [System.Windows.Forms.ToolTipIcon]::Info) } catch { }
        Open-Url ($base + '/')
    }
})
$mRestart.add_Click({ Invoke-Launcher 'restart' })
$mAuto.add_Click({ Set-AutoStart (-not (Test-Path -LiteralPath $startupLnk)) })
$mQuit.add_Click({ Invoke-Launcher 'stopquiet' })
$ni.add_MouseDoubleClick({ Open-Url ($base + '/') })

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 3000
$timer.add_Tick({
    $p = Get-Ping
    if ($p -and $p.ok) {
        if ($p.active -gt 0) { $ni.Text = '悠悠下载器 · 运行中（下载 ' + $p.active + ' 个）' }
        else { $ni.Text = '悠悠下载器 · 运行中' }
    } else {
        $ni.Text = '悠悠下载器 · 服务已停止'
    }
})
$timer.Start()

try { $ni.ShowBalloonTip(3000, '悠悠下载器', '下载服务已就绪。在网页视频 / 图片右上角点按钮即可下载。', [System.Windows.Forms.ToolTipIcon]::Info) } catch { }

try {
    [System.Windows.Forms.Application]::Run((New-Object System.Windows.Forms.ApplicationContext))
} finally {
    $ni.Visible = $false
    $ni.Dispose()
    try { $mutex.ReleaseMutex() } catch { }
}