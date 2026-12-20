param(
    [string]$Url = '',
    [string]$SaveDir = '',
    [int]$Limit = 0
)

# X / Twitter 下载入口：单条帖子、博主主页、点赞页、媒体页都走这里。
# 图片 / 视频由 gallery-dl 抓；单条帖子里的视频先用 yt-dlp 拿最高画质，失败再退回 gallery-dl。
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
Set-Location -LiteralPath $root

$exe = Join-Path $root '工具\gallery-dl.exe'
$ytExe = Join-Path $root '工具\yt-dlp.exe'
$cookieFile = Join-Path $root '配置\cookies.txt'
$configPath = Join-Path $root '配置\config.json'

if (-not (Test-Path -LiteralPath $exe)) {
    Write-Host ''
    Write-Host '  [错误] 缺少 工具\gallery-dl.exe，无法下载 X。' -ForegroundColor Red
    Write-Host '  请把整个 M3U8下载器 文件夹保持完整。' -ForegroundColor DarkGray
    exit 1
}

if (-not $Url) {
    Write-Host ''
    Write-Host '  粘贴 X 链接，例如：' -ForegroundColor Cyan
    Write-Host '    https://x.com/nasa                     博主主页' -ForegroundColor DarkGray
    Write-Host '    https://x.com/nasa/status/1234567890   单条帖子（视频）' -ForegroundColor DarkGray
    Write-Host '    https://x.com/i/history/likes          我点赞过的内容' -ForegroundColor DarkGray
    Write-Host ''
    try { $Url = (Read-Host '  X 链接').Trim().Trim('"').Trim("'") } catch { exit 1 }
}
$Url = $Url.Trim().Trim('"').Trim("'")
if (-not $Url) { exit 1 }

# 只接受 x.com / twitter.com
$uri = $null
try { $uri = [Uri]$Url } catch { }
if (-not $uri -or $uri.Host.ToLower() -notmatch '(^|\.)(x\.com|twitter\.com)$') {
    Write-Host ''
    Write-Host '  [错误] 这不是 X / Twitter 链接。' -ForegroundColor Red
    exit 1
}

$parts = @($uri.AbsolutePath.Trim('/') -split '/' | Where-Object { $_ } | ForEach-Object { [Uri]::UnescapeDataString($_) })
$reserved = @('home', 'explore', 'search', 'notifications', 'messages', 'settings', 'compose', 'login', 'logout', 'tos', 'privacy', 'about', 'download', 'jobs')

$mode = 'user'       # user / status / likes / bookmarks / media / replies
$user = ''           # 博主名
$label = ''          # 保存目录名
$statusId = ''
$isStatus = $false

if ($parts.Count -ge 1) {
    $p0 = [string]$parts[0]
    $p1 = if ($parts.Count -ge 2) { [string]$parts[1] } else { '' }
    $p2 = if ($parts.Count -ge 3) { [string]$parts[2] } else { '' }

    if ($p0 -ieq 'i' -and $p1 -ieq 'history' -and $p2 -ieq 'likes') {
        $mode = 'likes'; $label = '我的喜欢'
    } elseif ($p0 -ieq 'i' -and $p1 -ieq 'bookmarks') {
        $mode = 'bookmarks'; $label = '我的书签'
    } elseif ($p0 -ieq 'i' -and $p1 -ieq 'status' -and $p2 -match '^\d+$') {
        $mode = 'status'; $isStatus = $true; $statusId = $p2; $user = 'i'; $label = 'i'
    } elseif ($p0 -match '^[A-Za-z0-9_]{1,15}$') {
        $user = $p0
        if ($p1 -ieq 'status' -and $p2 -match '^\d+$') {
            $mode = 'status'; $isStatus = $true; $statusId = $p2; $label = $user
        } elseif ($p1 -ieq 'likes') {
            $mode = 'likes'; $label = $user + '-likes'
        } elseif ($p1 -ieq 'media') {
            $mode = 'media'; $label = $user + '-media'
        } elseif ($p1 -ieq 'with_replies') {
            $mode = 'replies'; $label = $user + '-replies'
        } else {
            $mode = 'user'; $label = $user
        }
    }
}

if (-not $label) {
    Write-Host ''
    Write-Host '  [错误] 链接里没有识别到 X 用户名。' -ForegroundColor Red
    Write-Host '  支持：博主主页 / 单条帖子 / 点赞页 / 媒体页' -ForegroundColor DarkGray
    exit 1
}
if ($mode -eq 'user' -and $reserved -contains $user.ToLower()) {
    Write-Host ''
    Write-Host '  [错误] 这是 X 的功能页，不是博主主页。' -ForegroundColor Red
    exit 1
}

# ---------- 保存目录 ----------
$baseDir = if ($SaveDir) { $SaveDir } else { Join-Path $root 'output' }
if (-not [IO.Path]::IsPathRooted($baseDir)) { $baseDir = Join-Path $root $baseDir }
$xRoot = Join-Path $baseDir 'x'
$target = Join-Path $xRoot $label
if (-not (Test-Path -LiteralPath $target)) { New-Item -ItemType Directory -Force -Path $target | Out-Null }
$archive = Join-Path $xRoot 'archive.sqlite3'

# ---------- 代理 ----------
function Test-LocalPort([int]$port) {
    $c = $null
    try {
        $c = New-Object System.Net.Sockets.TcpClient
        $iar = $c.BeginConnect('127.0.0.1', $port, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne(400)) { $c.Close(); return $false }
        $c.EndConnect($iar)
        $c.Close()
        return $true
    } catch {
        if ($c) { try { $c.Close() } catch { } }
        return $false
    }
}

$proxy = ''
try {
    if (Test-Path -LiteralPath $configPath) {
        $cfg = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($cfg.Proxy -and ([string]$cfg.Proxy).Trim() -and ([string]$cfg.Proxy).Trim() -ine 'auto') {
            $proxy = ([string]$cfg.Proxy).Trim()
        }
    }
} catch { }
if (-not $proxy) {
    foreach ($p in @(7897, 7890, 7891, 10808, 10809, 1080, 8888, 8080)) {
        if (Test-LocalPort $p) { $proxy = 'http://127.0.0.1:' + $p; break }
    }
}

# ---------- 登录 Cookie ----------
$hasCookieFile = Test-Path -LiteralPath $cookieFile
$hasAuth = $false
if ($hasCookieFile) {
    try {
        $ck = Get-Content -LiteralPath $cookieFile -Raw -Encoding UTF8
        foreach ($line in @($ck -split "`r?`n")) {
            $f = @($line -split "`t")
            if ($f.Count -ge 6 -and ($f[0] -match '(^|\.)(x|twitter)\.com$') -and ($f[5] -eq 'auth_token')) {
                $hasAuth = $true
                break
            }
        }
    } catch { }
}

# ---------- 单条帖子里的视频：yt-dlp 拿最高画质 ----------
function Invoke-XVideoPost {
    param([string]$PostUrl)
    if (-not (Test-Path -LiteralPath $ytExe)) {
        Write-Host '  [视频] 缺少 yt-dlp.exe，改用 gallery-dl 抓。' -ForegroundColor Yellow
        return 'NOYT'
    }
    $baseArgs = @('--no-warnings', '--socket-timeout', '120', '--extractor-retries', '3')
    if ($hasCookieFile) { $baseArgs += @('--cookies', $cookieFile) }
    if ($proxy) { $baseArgs += @('--proxy', $proxy) }

    $probeArgs = $baseArgs + @('-g', $PostUrl)
    $probe = & $ytExe @probeArgs 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $probe) {
        Write-Host '  [视频] yt-dlp 没解析到视频，改用 gallery-dl 再试。' -ForegroundColor DarkGray
        return 'NONE'
    }

    Write-Host '  [视频] 发现视频，开始分片下载并合并音视频...' -ForegroundColor Cyan
    $ytArgs = $baseArgs + @(
        '--concurrent-fragments', '16',
        '--retries', '20',
        '--fragment-retries', '20',
        '--merge-output-format', 'mp4',
        '-o', (Join-Path $target '%(id)s.%(ext)s')
    )
    $ytArgs += $PostUrl

    for ($attempt = 1; $attempt -le 3; $attempt++) {
        if ($attempt -gt 1) {
            Write-Host ('  [视频] 第 ' + $attempt + ' 次重试...') -ForegroundColor DarkGray
            Start-Sleep -Seconds (2 * $attempt)
        }
        & $ytExe @ytArgs
        if ($LASTEXITCODE -eq 0) { return 'OK' }
    }
    return 'FAIL'
}

$before = @(Get-ChildItem -LiteralPath $target -Recurse -File -ErrorAction SilentlyContinue |
           Where-Object { $_.Extension -in @('.jpg','.jpeg','.png','.webp','.gif','.mp4','.mov','.webm','.m4v') }).Count

$videoCode = 'NONE'
if ($isStatus) {
    $videoCode = Invoke-XVideoPost -PostUrl $Url
    if ($videoCode -eq 'OK') {
        Write-Host '  [视频] 下载完成。' -ForegroundColor Green
    } elseif ($videoCode -in @('FAIL', 'NOYT')) {
        Write-Host '  [视频] yt-dlp 没下成，交给 gallery-dl 继续试。' -ForegroundColor Yellow
    }
}

# ---------- gallery-dl ----------
$args = @('--config-ignore', '--windows-filenames', '--retries', '10', '--http-timeout', '120')
if ($hasCookieFile) { $args += @('--cookies', $cookieFile) }
if ($proxy) { $args += @('--proxy', $proxy) }
$args += @('-D', $target, '--download-archive', $archive)
if ($Limit -gt 0) { $args += @('--post-range', ('1-' + $Limit)) }
# 单条帖子：yt-dlp 已经拿到视频时，gallery-dl 只补图片；没拿到时让它连视频一起抓
if ($isStatus -and $videoCode -eq 'OK') {
    $args += @('--filter', 'extension not in ("mp4","m4v","webm","mov")')
}
$args += $Url

Write-Host ''
Write-Host '==================================================' -ForegroundColor Cyan
$modeText = switch ($mode) {
    'status'    { 'X 单条帖子' }
    'likes'     { 'X 点赞页' }
    'bookmarks' { 'X 书签页' }
    'media'     { 'X 媒体页' }
    'replies'   { 'X 主页（含回复）' }
    default     { 'X 博主主页' }
}
Write-Host ('  ' + $modeText + '  ' + $label) -ForegroundColor Cyan
Write-Host '==================================================' -ForegroundColor Cyan
Write-Host ('  目标：' + $Url) -ForegroundColor DarkGray
Write-Host ('  保存：' + $target) -ForegroundColor DarkGray
Write-Host ('  代理：' + $(if ($proxy) { $proxy } else { '未检测到' })) -ForegroundColor DarkGray
Write-Host ('  登录态：' + $(if ($hasAuth) { 'cookies.txt（含 X auth_token）' } else { '未检测到 X 登录 Cookie，受限内容可能失败' })) -ForegroundColor $(if ($hasAuth) { 'DarkGray' } else { 'Yellow' })
if ($Limit -gt 0) { Write-Host ('  数量：最近 ' + $Limit + ' 条') -ForegroundColor DarkGray }
Write-Host '  已下载过的内容会自动跳过，只补新内容。' -ForegroundColor DarkGray
Write-Host '==================================================' -ForegroundColor Cyan
Write-Host ''

& $exe @args
$code = $LASTEXITCODE
if ($videoCode -in @('FAIL', 'NOYT') -and $code -eq 0 -and $isStatus) {
    $gotVideo = @(Get-ChildItem -LiteralPath $target -Recurse -File -ErrorAction SilentlyContinue |
                  Where-Object { $_.Extension -in @('.mp4','.mov','.webm','.m4v') }).Count
    if ($gotVideo -eq 0) { $code = 1 }
}

$after = @(Get-ChildItem -LiteralPath $target -Recurse -File -ErrorAction SilentlyContinue |
           Where-Object { $_.Extension -in @('.jpg','.jpeg','.png','.webp','.gif','.mp4','.mov','.webm','.m4v') }).Count
$added = $after - $before
Write-Host ''
Write-Host ('  文件位置：' + $target) -ForegroundColor DarkGray
Write-Host ('  本次新增：' + $added + ' 个；目录现有：' + $after + ' 个') -ForegroundColor $(if ($added -gt 0) { 'Green' } else { 'Yellow' })
if ($code -ne 0) {
    Write-Host '  [失败] X 下载未完成。常见原因：代理没开、cookies.txt 过期、该账号受限或内容不是公开的。' -ForegroundColor Red
} else {
    Write-Host '  [完成] X 下载结束。' -ForegroundColor Green
}
exit $code
