<#
  网页视频抓取服务（配合浏览器插件使用）
  · 在本机 127.0.0.1 起一个只有本机能访问的小服务，接收插件抓到的视频地址
  · 用本目录的 N_m3u8DL-RE + ffmpeg 下载到指定目录，自动带上 Cookie / Referer / UA
  · 下载进度写进内存，插件面板和本窗口都能看到
#>
param(
    [int]$Port = 0
)

$ErrorActionPreference = 'Continue'
# $scriptDir = 程序 目录（脚本自己所在），$root = 软件根目录（悠悠下载器）
$scriptDir = $PSScriptRoot
$root = Split-Path -Parent $scriptDir
$exe = Join-Path $root '工具\N_m3u8DL-RE.exe'
$ff = Join-Path $root '工具\ffmpeg.exe'
$tmp = Join-Path $root '运行数据\tmp'
$logDir = Join-Path $root '运行数据\Logs'
$cfgPath = Join-Path $root '配置\config.json'
$VIDEO_EXT = @('.mp4', '.mkv', '.ts', '.flv', '.m4a', '.aac', '.webm', '.mov', '.avi', '.m4v')
$IMAGE_EXT = @('.jpg', '.jpeg', '.png', '.webp', '.gif', '.avif', '.heic', '.bmp')

if (-not (Test-Path -LiteralPath $exe)) {
    Write-Host '[!] 工具\N_m3u8DL-RE.exe 不在了，请确认「工具」文件夹完整。' -ForegroundColor Red
    Start-Sleep -Seconds 3
    exit 1
}
New-Item -ItemType Directory -Force -Path $tmp, $logDir | Out-Null

# ---------- 配置 ----------
if (-not (Test-Path -LiteralPath $cfgPath)) {
    $default = @{
        Port = 18632
        DownloadDir = ''
        Threads = 64
        MaxParallel = 2
        NameMode = 'title'
    } | ConvertTo-Json
    [System.IO.File]::WriteAllText($cfgPath, $default, [System.Text.UTF8Encoding]::new($false))
}
try { $cfg = Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $cfg = [pscustomobject]@{ Port = 18632; DownloadDir = ''; Threads = 16; NameMode = 'title' } }

if (-not $Port) { if ($cfg.Port) { $Port = [int]$cfg.Port } else { $Port = 18632 } }
$script:downloadDir = if ($cfg.DownloadDir -and $cfg.DownloadDir.Trim()) { $cfg.DownloadDir.Trim() } else { Join-Path $root 'output' }
# 搬移自愈：配置里的目录所在盘不在了（整个文件夹被搬到别的机器/别的盘），就退回本目录 output
try {
    $driveRoot = [System.IO.Path]::GetPathRoot($script:downloadDir)
    if ($driveRoot -and -not (Test-Path -LiteralPath $driveRoot)) {
        Write-Host ('[i] 配置里的下载目录所在盘不在了（' + $script:downloadDir + '），改用本目录 output') -ForegroundColor Yellow
        $script:downloadDir = Join-Path $root 'output'
    }
} catch { }
$script:threads = if ($cfg.Threads) { [int]$cfg.Threads } else { 64 }
$script:nameMode = if ($cfg.NameMode) { [string]$cfg.NameMode } else { 'title' }
# 并行下载几个任务（1~5）
$script:maxParallel = 2
if ($null -ne $cfg.MaxParallel) { $script:maxParallel = [int]$cfg.MaxParallel }
if ($script:maxParallel -lt 1) { $script:maxParallel = 1 }
if ($script:maxParallel -gt 5) { $script:maxParallel = 5 }
New-Item -ItemType Directory -Force -Path $script:downloadDir | Out-Null

# ---------- yt-dlp（YouTube / X / Instagram 等站点） ----------
$script:ytdlp = Join-Path $root '工具\yt-dlp.exe'
$script:imageWorker = Join-Path $scriptDir 'image_dl.ps1'
$script:psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
if (-not (Test-Path -LiteralPath $script:psExe)) { $script:psExe = 'powershell.exe' }
$script:proxy = ''
if ($cfg.Proxy) { $script:proxy = ([string]$cfg.Proxy).Trim() }

# 代理：配置里写 auto 或留空时，自动探测常见本地代理端口（Clash / v2rayN 等）
# 代理探测结果缓存：以前每次 /ping 都要逐个端口试 400ms，面板一轮询就把服务拖死
$script:proxyCache = ''
$script:proxyCacheAt = [datetime]::MinValue
function Get-ProxyUrl {
    if ($script:proxy -and $script:proxy -ine 'auto') { return $script:proxy }
    if (((Get-Date) - $script:proxyCacheAt).TotalSeconds -lt 30) { return $script:proxyCache }
    $found = ''
    foreach ($p in @(7897, 7890, 7891, 10808, 10809, 1080, 8888, 8080)) {
        $c = $null
        try {
            $c = New-Object System.Net.Sockets.TcpClient
            $iar = $c.BeginConnect('127.0.0.1', $p, $null, $null)
            if (-not $iar.AsyncWaitHandle.WaitOne(150)) { $c.Close(); continue }
            $c.EndConnect($iar)
            $c.Close()
            $found = ('http://127.0.0.1:' + $p)
            break
        } catch { if ($c) { try { $c.Close() } catch { } } }
    }
    $script:proxyCache = $found
    $script:proxyCacheAt = Get-Date
    return $found
}

# 这些站点页面里没有可直下的分片，必须交给 yt-dlp 解析
function Test-NeedsExtractor([string]$u) {
    if (-not $u) { return $false }
    try { $h = ([System.Uri]$u).Host.ToLower() } catch { return $false }
    return ($h -match '(^|\.)(youtube\.com|youtu\.be|instagram\.com|twitter\.com|x\.com|tiktok\.com|facebook\.com|fb\.watch|vimeo\.com|twitch\.tv|reddit\.com)$')
}

# X / Twitter：yt-dlp 只认单条帖子，主页 / 点赞页 / 媒体页要交给 x_dl.ps1（gallery-dl）
function Test-IsXUrl([string]$u) {
    if (-not $u) { return $false }
    try { $h = ([System.Uri]$u).Host.ToLower() } catch { return $false }
    return ($h -match '(^|\.)(x\.com|twitter\.com)$')
}
function Test-IsXStatus([string]$u) {
    try { $p = ([System.Uri]$u).AbsolutePath } catch { return $false }
    return ($p -match '^/(?:[A-Za-z0-9_]{1,15}|i)/status(?:es)?/\d+')
}
function Test-IsXBatchPage([string]$u) {
    if (-not (Test-IsXUrl $u)) { return $false }
    try { $p = ([System.Uri]$u).AbsolutePath.TrimEnd('/') } catch { return $false }
    if ($p -match '^/i/(history/likes|bookmarks)$') { return $true }
    if ($p -match '^/[A-Za-z0-9_]{1,15}/(likes|media|with_replies|tweets)$') { return $true }
    if ($p -match '^/([A-Za-z0-9_]{1,15})$') {
        $seg = $Matches[1].ToLower()
        $reserved = @('home', 'explore', 'search', 'notifications', 'messages', 'settings', 'compose', 'login', 'logout', 'tos', 'privacy', 'about', 'download', 'jobs')
        return (-not ($reserved -contains $seg))
    }
    return $false
}

function Save-Config {
    $o = @{
        Port        = $Port
        DownloadDir = $script:downloadDir
        Threads     = $script:threads
        MaxParallel = $script:maxParallel
        NameMode    = $script:nameMode
        Proxy       = $script:proxy
    }
    try { [System.IO.File]::WriteAllText($cfgPath, ($o | ConvertTo-Json), [System.Text.UTF8Encoding]::new($false)) } catch { }
}

# ---------- 记录 ----------
$script:logFile = Join-Path $logDir ('sniff_' + (Get-Date -Format 'yyyyMMdd') + '.log')
function Write-Log([string]$msg, [string]$color = 'Gray') {
    $line = ('[' + (Get-Date -Format 'HH:mm:ss') + '] ' + $msg)
    Write-Host $line -ForegroundColor $color
    try { [System.IO.File]::AppendAllText($script:logFile, ($line + "`r`n"), [System.Text.UTF8Encoding]::new($true)) } catch { }
}

# ---------- 文件命名 ----------
function Test-NumberUsed([string]$dir, [int]$n) {
    # 只要目录里有 "n.mp4" / "n_标题.mp4" / "n 标题.mp4" 就算这个号被占了
    $prefixes = @([string]$n + '.', [string]$n + '_', [string]$n + ' ')
    try {
        foreach ($f in (Get-ChildItem -LiteralPath $dir -File -ErrorAction SilentlyContinue)) {
            foreach ($p in $prefixes) {
                if ($f.Name.StartsWith($p, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
            }
        }
    } catch { }
    return $false
}
function Find-FreeNumber([string]$dir) {
    for ($n = 1; $n -le 999; $n++) { if (-not (Test-NumberUsed $dir $n)) { return $n } }
    return 0
}
function Get-SafeName([string]$s) {
    if (-not $s) { return '' }
    $s = $s -replace '[\\/:*?"<>|\r\n\t]', ' '
    $s = $s -replace '\s+', ' '
    $s = $s.Trim().Trim('.')
    if ($s.Length -gt 100) { $s = $s.Substring(0, 100).Trim() }
    return $s
}

# 插件没给标题（或只给了 video）时，回头去页面抓 og:title / <title>
function Get-PageTitle([string]$pageUrl, [string]$cookie, [string]$ua) {
    if (-not $pageUrl) { return '' }
    try {
        $h = @{}
        if ($ua) { $h['User-Agent'] = $ua }
        if ($cookie) { $h['Cookie'] = $cookie }
        $r = Invoke-WebRequest -Uri $pageUrl -TimeoutSec 15 -UseBasicParsing -MaximumRedirection 5 -Headers $h
        $html = [string]$r.Content
        $m = [regex]::Match($html, '<meta[^>]+property=["'']og:title["''][^>]+content=["''](?<t>[^"'']*)')
        if (-not $m.Success) { $m = [regex]::Match($html, '<meta[^>]+content=["''](?<t>[^"'']*)["''][^>]+property=["'']og:title["'']') }
        if (-not $m.Success) { $m = [regex]::Match($html, '<title[^>]*>(?<t>[\s\S]*?)</title>') }
        if ($m.Success) {
            $t = [System.Net.WebUtility]::HtmlDecode($m.Groups['t'].Value)
            $t = $t -replace '\s*[-_|]\s*(哔哩哔哩|bilibili|YouTube|腾讯视频|爱奇艺|优酷|芒果TV|西瓜视频|抖音|AcFun|Acfun).*$', ''
            return $t.Trim()
        }
    } catch { }
    return ''
}

# 从目录里的 cookies.txt 取与该域名匹配的 Cookie 头（插件没带 Cookie 时兜底）
function Get-CookieHeaderFromFile([string]$u) {
    $ckPath = Join-Path $root '配置\cookies.txt'
    if ($cfg.Cookies -and ([string]$cfg.Cookies).Trim()) { $ckPath = ([string]$cfg.Cookies).Trim() }
    if (-not (Test-Path -LiteralPath $ckPath)) { return '' }
    $hostName = ''
    try { $hostName = ([Uri]$u).Host.ToLower() } catch { return '' }
    if (-not $hostName) { return '' }
    # X 的图片在 pbs.twimg.com 上，登录态却存在 x.com 域，要一起带上
    $doms = @($hostName)
    if ($hostName -match '(^|\.)twimg\.com$') { $doms += 'x.com'; $doms += 'twitter.com' }
    $parts = @()
    try {
        foreach ($line in [System.IO.File]::ReadAllLines($ckPath)) {
            if (-not $line -or $line.Trim().StartsWith('#')) { continue }
            $f = $line -split "`t"
            if ($f.Count -lt 7) { continue }
            $dom = $f[0].Trim().TrimStart('.').ToLower()
            if (-not $dom) { continue }
            foreach ($d in $doms) {
                if ($d -eq $dom -or $d.EndsWith('.' + $dom)) { $parts += ($f[5] + '=' + $f[6]); break }
            }
        }
    } catch { }
    return ($parts -join '; ')
}

# 内核报的是 "35.43MBps" 这种字符串，统一换算成看得懂的 MB/s
function Format-SpeedBps([string]$raw) {
    if (-not $raw) { return '' }
    $m = [regex]::Match($raw, '([\d.]+)\s*([KMGkmg])?Bps')
    if (-not $m.Success) { return $raw }
    $v = [double]$m.Groups[1].Value
    switch ($m.Groups[2].Value.ToUpper()) {
        'K' { $v = $v / 1024 }
        'G' { $v = $v * 1024 }
    }
    if ($v -ge 1024) { return ([math]::Round($v / 1024, 2)).ToString() + ' GB/s' }
    if ($v -ge 10) { return ([math]::Round($v, 1)).ToString() + ' MB/s' }
    return ([math]::Round($v, 2)).ToString() + ' MB/s'
}

# ---------- 任务队列 ----------
$script:jobs = New-Object System.Collections.ArrayList
$script:running = New-Object System.Collections.ArrayList   # 并行下载中的任务（最多 $script:maxParallel 个）
$script:seq = 0

# X/Twitter 的图片地址如果只带 name=orig 而不带 format，pbs.twimg.com 会返回 404。
# 统一补成 format=jpg&name=orig，兼容旧插件已经抓到的地址。
function Normalize-TwitterImageUrl([string]$u) {
    if ($u -match '^https?://pbs\.twimg\.com/media/') {
        if ($u -notmatch '[?&]format=') {
            if ($u.Contains('?')) { return $u + '&format=jpg' }
            return $u + '?format=jpg'
        }
    }
    return $u
}

function New-Job([string]$url, [string]$title, [string]$pageUrl, [string]$cookie, [string]$ua, [string]$kind, [string[]]$images = @()) {
    $url = Normalize-TwitterImageUrl $url
    if ($images.Count -gt 0) {
        $images = @($images | ForEach-Object { Normalize-TwitterImageUrl ([string]$_) })
    }
    $script:seq++
    $id = 'j' + $script:seq
    $safe = Get-SafeName $title
    # 标题为空或是占位的 video / Untitled，就回头从页面本身取标题
    if ($script:nameMode -eq 'title' -and ((-not $safe) -or ($safe -ieq 'video') -or ($safe -ieq 'untitled') -or ($safe -ieq '无标题'))) {
        $safe = Get-SafeName (Get-PageTitle $pageUrl $cookie $ua)
    }
    $num = Find-FreeNumber $script:downloadDir
    $saveName = ''
    if ($script:nameMode -eq 'title' -and $safe) { $saveName = $safe }
    if (-not $saveName) { if ($num -gt 0) { $saveName = [string]$num } else { $saveName = 'video_' + (Get-Date -Format 'HHmmss') } }
    # 重名就加序号，绝不覆盖旧文件
    $base = $saveName
    $i = 2
    while ($true) {
        $dup = $false
        foreach ($ext in ($VIDEO_EXT + $IMAGE_EXT)) { if (Test-Path -LiteralPath (Join-Path $script:downloadDir ($saveName + $ext))) { $dup = $true; break } }
        # 并行下载时，同名的排队中/下载中任务也算占名，避免两个任务抢同一个文件名
        if (-not $dup) {
            foreach ($q in $script:jobs) {
                if (($q['state'] -in @('排队中', '下载中')) -and ($q['saveName'] -ieq $saveName)) { $dup = $true; break }
            }
        }
        if (-not $dup) { break }
        $saveName = $base + '_' + $i
        $i++
    }
    $jobLog = Join-Path $logDir ('job_' + $id + '.log')
    $job = @{
        id = $id; url = $url; title = $title; pageUrl = $pageUrl; cookie = $cookie; ua = $ua
        kind = $kind; saveName = $saveName; log = $jobLog; images = @($images)
        state = '排队中'; percent = 0; speed = ''; size = ''; file = ''
        addedAt = (Get-Date -Format 'HH:mm:ss'); startedAt = ''; endedAt = ''; msg = ''
    }
    [void]$script:jobs.Add($job)
    return $job
}

function Start-Job_Download($job) {
    $jobLog = $job.log
    if (Test-Path -LiteralPath $jobLog) { Remove-Item -LiteralPath $jobLog -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath ($jobLog + '.err')) { Remove-Item -LiteralPath ($jobLog + '.err') -Force -ErrorAction SilentlyContinue }

    # 直链视频（mp4/flv/ts/mkv 之类）下载器内核不认，用 ffmpeg 原样搬下来
    $kindUp = ([string]$job.kind).ToUpper()
    if ($kindUp -in @('IMG', 'IMGSET')) {
        # 图片：一条帖子可能有多张，统一交给 image_dl.ps1 子进程按顺序抓
        $imgUrls = @()
        foreach ($iu in @($job['images'])) { if ($iu -and ([string]$iu).Trim()) { $imgUrls += ([string]$iu).Trim() } }
        if ($imgUrls.Count -eq 0 -and $job.url) { $imgUrls = @(([string]$job.url).Trim()) }
        if ($imgUrls.Count -eq 0) {
            $job['state'] = '失败'
            $job['msg'] = '没有图片地址'
            Write-Log ('失败 ' + $job.id + ' 没有图片地址') 'Red'
            return $false
        }
        if (-not (Test-Path -LiteralPath $script:imageWorker)) {
            $job['state'] = '失败'
            $job['msg'] = '缺少 image_dl.ps1'
            Write-Log ('失败 ' + $job.id + ' 缺少 image_dl.ps1') 'Red'
            return $false
        }
        $jobTmp = Join-Path $tmp $job.id
        New-Item -ItemType Directory -Force -Path $jobTmp | Out-Null
        $reqFile = Join-Path $jobTmp 'req.json'
        $imgCookie = [string]$job.cookie
        if (-not $imgCookie) { $imgCookie = Get-CookieHeaderFromFile $imgUrls[0] }
        $payload = @{
            urls     = @($imgUrls)
            saveName = $job.saveName
            dir      = $script:downloadDir
            referer  = $job.pageUrl
            ua       = $job.ua
            cookie   = $imgCookie
            proxy    = (Get-ProxyUrl)
        }
        [System.IO.File]::WriteAllText($reqFile, ($payload | ConvertTo-Json -Depth 4), [System.Text.UTF8Encoding]::new($false))
        $argStr = '-NoProfile -ExecutionPolicy Bypass -File "' + $script:imageWorker + '" "' + $reqFile + '"'
        $job['method'] = 'image'
        $job['imageCount'] = $imgUrls.Count

    } elseif ($kindUp -eq 'YTDLP') {
        # YouTube / X / Instagram 等：交给 yt-dlp 解析并合并成 mp4
        $baseOut = Join-Path $script:downloadDir $job.saveName
        $outTpl = $baseOut.Replace('%', '%%')
        $argStr = '--no-playlist --no-warnings --newline --no-mtime --no-part' +
                  ' -f "bv*+ba/b" --merge-output-format mp4' +
                  ' --ffmpeg-location "' + $ff + '"' +
                  ' --retries 20 --fragment-retries 20 --socket-timeout 120 --extractor-retries 3 --concurrent-fragments 16' +
                  ' -o "' + $outTpl + '.%(ext)s"'
        $px = Get-ProxyUrl
        if ($px) { $argStr += ' --proxy "' + $px + '"' }
        # 登录态：X / Instagram 的成人限制、私密内容，游客身份拿不到媒体，必须带 cookies
        $ckPath = Join-Path $root '配置\cookies.txt'
        if ($cfg.Cookies -and ([string]$cfg.Cookies).Trim()) { $ckPath = ([string]$cfg.Cookies).Trim() }
        if (Test-Path -LiteralPath $ckPath) { $argStr += ' --cookies "' + $ckPath + '"' }
        if ($job.ua) { $argStr += ' --user-agent "' + ($job.ua -replace '"', '') + '"' }
        if ($job.pageUrl) { $argStr += ' --referer "' + ($job.pageUrl -replace '"', '') + '"' }
        $argStr += ' "' + $job.url + '"'
        $job['method'] = 'ytdlp'
        $job['outFile'] = $baseOut + '.mp4'

    } elseif ($kindUp -eq 'XDL') {
        # X 主页 / 点赞页 / 媒体页：交给 x_dl.ps1（gallery-dl）批量抓图片和视频
        $xWorker = Join-Path $scriptDir 'x_dl.ps1'
        if (-not (Test-Path -LiteralPath $xWorker)) {
            $job['state'] = '失败'
            $job['msg'] = '缺少 x_dl.ps1'
            Write-Log ('失败 ' + $job.id + ' 缺少 x_dl.ps1') 'Red'
            return $false
        }
        $argStr = '-NoProfile -ExecutionPolicy Bypass -File "' + $xWorker + '" -Url "' + $job.url + '" -SaveDir "' + $script:downloadDir + '"'
        $job['method'] = 'xdl'

    } elseif ($kindUp -in @('MP4', 'FLV', 'TS', 'MKV', 'WEBM', 'MOV', 'AVI', 'M4V')) {
        $ext = '.mp4'
        if ($kindUp -eq 'FLV') { $ext = '.flv' }
        elseif ($kindUp -eq 'TS') { $ext = '.ts' }
        elseif ($kindUp -eq 'MKV') { $ext = '.mkv' }
        elseif ($kindUp -eq 'WEBM') { $ext = '.webm' }
        elseif ($kindUp -eq 'MOV') { $ext = '.mov' }
        elseif ($kindUp -eq 'AVI') { $ext = '.avi' }
        elseif ($kindUp -eq 'M4V') { $ext = '.m4v' }

        $outFile = Join-Path $script:downloadDir ($job.saveName + $ext)
        $hdr = ''
        if ($job.ua) { $hdr += 'User-Agent: ' + ($job.ua -replace '"', '') + "`r`n" }
        if ($job.pageUrl) { $hdr += 'Referer: ' + ($job.pageUrl -replace '"', '') + "`r`n" }
        if ($job.cookie) {
            $ck = $job.cookie -replace '"', ''
            if ($ck.Length -gt 3000) { $ck = $ck.Substring(0, 3000) }
            $hdr += 'Cookie: ' + $ck + "`r`n"
        }
        $argStr = '-hide_banner -y -loglevel error -tls_verify 0'
        if ($hdr) { $argStr += ' -headers "' + $hdr + '"' }
        $argStr += ' -i "' + $job.url + '" -c copy -movflags +faststart "' + $outFile + '"'
        $job['method'] = 'ffmpeg'
        $job['outFile'] = $outFile
    } else {
        # 每个任务一个独立的分片目录，并行下载时不会互相踩
        $jobTmp = Join-Path $tmp $job.id
        New-Item -ItemType Directory -Force -Path $jobTmp | Out-Null

        $argStr = '"' + $job.url + '" --auto-select' +
                  ' --tmp-dir "' + $jobTmp + '"' +
                  ' --save-dir "' + $script:downloadDir + '"' +
                  ' --save-name "' + $job.saveName + '"' +
                  ' --mux-after-done format=mp4' +
                  ' --ffmpeg-binary-path "' + $ff + '"' +
                  ' --thread-count ' + $script:threads +
                  ' --download-retry-count 8' +
                  ' --http-request-timeout 30' +
                  ' -mt'
        if ($job.ua) { $argStr += ' -H "User-Agent: ' + ($job.ua -replace '"', '') + '"' }
        if ($job.pageUrl) { $argStr += ' -H "Referer: ' + ($job.pageUrl -replace '"', '') + '"' }
        if ($job.cookie) {
            $ck = $job.cookie -replace '"', ''
            if ($ck.Length -gt 3000) { $ck = $ck.Substring(0, 3000) }
            $argStr += ' -H "Cookie: ' + $ck + '"'
        }
        $job['method'] = 'engine'
    }

    try {
        # 输出直接重定向到文件：服务端只读文件尾巴，绝不会因为读管道被卡住
        $exePath = if ($job['method'] -eq 'ffmpeg') { $ff } elseif ($job['method'] -eq 'ytdlp') { $script:ytdlp } elseif ($job['method'] -eq 'image') { $script:psExe } elseif ($job['method'] -eq 'xdl') { $script:psExe } else { $exe }
        $proc = Start-Process -FilePath $exePath -ArgumentList $argStr -RedirectStandardOutput $jobLog -RedirectStandardError ($jobLog + '.err') -WindowStyle Hidden -PassThru
        $job['proc'] = $proc
        $job['state'] = '下载中'
        $job['startedAt'] = (Get-Date -Format 'HH:mm:ss')
        Write-Log ('开始下载 ' + $job.id + '  ' + $job.saveName + '  [' + $job['method'] + ']  ' + $job.url) 'Cyan'
        return $true
    } catch {
        $job['state'] = '失败'
        $job['msg'] = ('启动失败: ' + $_.Exception.Message)
        Write-Log ('启动失败 ' + $job.id + ' ' + $_.Exception.Message) 'Red'
        return $false
    }
}

function Read-FileTail([string]$path, [int]$maxLen = 200000, [string]$enc = 'gbk') {
    if (-not (Test-Path -LiteralPath $path)) { return '' }
    try {
        $fs = New-Object System.IO.FileStream($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        try {
            $len = $fs.Length
            $readLen = [Math]::Min($len, $maxLen)
            [void]$fs.Seek($len - $readLen, [System.IO.SeekOrigin]::Begin)
            $buf = New-Object byte[] $readLen
            [void]$fs.Read($buf, 0, $readLen)
            $encoding = [System.Text.Encoding]::UTF8
            if ($enc -ne 'utf8') { try { $encoding = [System.Text.Encoding]::GetEncoding(936) } catch { $encoding = [System.Text.Encoding]::UTF8 } }
            return $encoding.GetString($buf)
        } finally { $fs.Dispose() }
    } catch { return '' }
}

function Update-Job($job) {
    if (-not $job) { return }
    $proc = $job['proc']
    if (-not $proc) { return }

    $txt = Read-FileTail $job.log
    if ($txt) {
        $mP = [regex]::Matches($txt, '(\d+(?:\.\d+)?)%')
        if ($mP.Count -gt 0) {
            $p = [double]$mP[$mP.Count - 1].Groups[1].Value
            if ($p -ge 0 -and $p -le 100) { $job['percent'] = [math]::Round($p, 1) }
        }
        $mS = [regex]::Matches($txt, '([\d.]+[KMG]?Bps)')
        if ($mS.Count -gt 0) { $job['speed'] = Format-SpeedBps $mS[$mS.Count - 1].Groups[1].Value }
        $mZ = [regex]::Matches($txt, '([\d.]+(?:MB|GB))/([\d.]+(?:MB|GB))')
        if ($mZ.Count -gt 0) { $job['size'] = $mZ[$mZ.Count - 1].Groups[1].Value + '/' + $mZ[$mZ.Count - 1].Groups[2].Value }

        # yt-dlp 的进度长这样：[download]  45.2% of  12.34MiB at  1.23MiB/s ETA 00:05
        if ($job['method'] -eq 'ytdlp') {
            $mY = [regex]::Matches($txt, '([\d.]+)\s*(KiB|MiB|GiB)/s')
            if ($mY.Count -gt 0) {
                $last = $mY[$mY.Count - 1]
                $v = [double]$last.Groups[1].Value
                switch ($last.Groups[2].Value) {
                    'KiB' { $v = $v / 1024 }
                    'GiB' { $v = $v * 1024 }
                }
                if ($v -ge 10) { $job['speed'] = ([math]::Round($v, 1)).ToString() + ' MB/s' }
                else { $job['speed'] = ([math]::Round($v, 2)).ToString() + ' MB/s' }
            }
            $mYz = [regex]::Matches($txt, 'of\s+([\d.]+)\s*(KiB|MiB|GiB)')
            if ($mYz.Count -gt 0) {
                $lz = $mYz[$mYz.Count - 1]
                $vz = [double]$lz.Groups[1].Value
                switch ($lz.Groups[2].Value) {
                    'KiB' { $vz = $vz / 1024 }
                    'GiB' { $vz = $vz * 1024 }
                }
                $job['size'] = ([math]::Round($vz, 1)).ToString() + ' MB'
            }
        }
    }

    # ffmpeg 直链下载没有百分比，就看落盘文件长了多大，并按大小增量算实时速度
    if ($job['method'] -eq 'ffmpeg') {
        $of = $job['outFile']
        if ($of -and (Test-Path -LiteralPath $of)) {
            try {
                $len = (Get-Item -LiteralPath $of -Force).Length
                $now = Get-Date
                if ($job['lastTime'] -and ($job['lastLen'] -ne $null)) {
                    $dt = ($now - $job['lastTime']).TotalSeconds
                    if ($dt -ge 0.25) {
                        $inst = (($len - [long]$job['lastLen']) / $dt) / 1MB
                        if ($inst -lt 0) { $inst = 0 }
                        $job['speed'] = if ($inst -ge 10) { ([math]::Round($inst, 1)).ToString() + ' MB/s' } else { ([math]::Round($inst, 2)).ToString() + ' MB/s' }
                        $job['lastLen'] = $len
                        $job['lastTime'] = $now
                    }
                } else {
                    $job['lastLen'] = $len
                    $job['lastTime'] = $now
                }
                $job['size'] = ([math]::Round($len / 1MB, 1)).ToString() + ' MB（下载中）'
            } catch { }
        }
    }

    $exited = $false
    try { $exited = $proc.HasExited } catch { $exited = $true }
    if (-not $exited) { return }

    # 退出码有时读不出来（PowerShell 5.1 的 Start-Process 老毛病），先等它落定再取
    $code = $null
    try {
        [void]$proc.WaitForExit(2000)
        $proc.Refresh()
        if ($null -ne $proc.ExitCode) { $code = [int]$proc.ExitCode }
    } catch { $code = $null }

    $made = Get-ChildItem -LiteralPath $script:downloadDir -File -ErrorAction SilentlyContinue |
            Where-Object { $_.BaseName -eq $job['saveName'] -and $_.Extension -in ($VIDEO_EXT + $IMAGE_EXT) } |
            Select-Object -First 1
    # 多图任务里第一张可能失败，成品会叫 标题_2.jpg 这种，放宽一点再找一次
    if (-not $made -and $job['method'] -eq 'image') {
        $made = Get-ChildItem -LiteralPath $script:downloadDir -File -ErrorAction SilentlyContinue |
                Where-Object { $_.BaseName.StartsWith($job['saveName'] + '_') -and $_.Extension -in $IMAGE_EXT } |
                Sort-Object LastWriteTime | Select-Object -First 1
    }

    # 成功判定：退出码 0，或者退出码读不出来但成品确实躺在目录里
    $succ = ($code -eq 0) -or (($null -eq $code -or $code -lt 0) -and $made -and $made.Length -gt 0)

    if ($succ) {
        $job['state'] = '完成'
        $job['percent'] = 100
        if ($job['method'] -eq 'xdl') {
            $job['msg'] = '见 x 目录'
            $job['size'] = '批量'
            Write-Log ('完成 ' + $job.id + '  X 批量下载结束，文件在下载目录的 x 子目录里') 'Green'
        } elseif ($made) {
            $job['file'] = $made.FullName
            if ($job['method'] -eq 'image') {
                $set = @(Get-ChildItem -LiteralPath $script:downloadDir -File -ErrorAction SilentlyContinue |
                         Where-Object { ($_.BaseName -eq $job['saveName'] -or $_.BaseName.StartsWith($job['saveName'] + '_')) -and $_.Extension -in $IMAGE_EXT })
                $sum = ($set | Measure-Object -Property Length -Sum).Sum
                if ($sum) {
                    if ($sum -lt 1MB) { $job['size'] = ([math]::Round($sum / 1KB, 1)).ToString() + ' KB' }
                    else { $job['size'] = ([math]::Round($sum / 1MB, 1)).ToString() + ' MB' }
                }
                $job['msg'] = ([string]$set.Count + ' 张')
                Write-Log ('完成 ' + $job.id + '  图片 ' + $set.Count + ' 张  ' + $job['size']) 'Green'
            } else {
                $job['size'] = ([math]::Round($made.Length / 1MB, 1)).ToString() + ' MB'
                Write-Log ('完成 ' + $job.id + '  ' + $made.Name + '  ' + $job['size']) 'Green'
            }
        } else {
            Write-Log ('完成 ' + $job.id + '（没找到成品文件，去目录看看）') 'Yellow'
        }
    } else {
        $job['state'] = '失败'
        $tail = ''
        $err = Read-FileTail ($job.log + '.err') 8000 'utf8'
        $src = if ($err -and $err.Trim()) { $err } else { $txt }
        try {
            $lines = @($src -split "`n" | Where-Object { $_.Trim() })
            $hits = @($lines | Where-Object { $_ -match 'ERROR|Exception|错误|失败|404|403|Forbidden|timed out|Not Found' })
            if ($hits.Count -gt 0) { $tail = ($hits | Select-Object -Last 2) -join ' | ' }
            elseif ($lines.Count -gt 0) { $tail = ($lines | Select-Object -Last 1) }
        } catch { }
        if ($tail.Length -gt 300) { $tail = $tail.Substring(0, 300) }
        $job['msg'] = ('退出码 ' + $code + ': ' + $tail)
        Write-Log ('失败 ' + $job.id + '  退出码 ' + $code + '  ' + $tail) 'Red'
    }
    $job['endedAt'] = (Get-Date -Format 'HH:mm:ss')
    try { $proc.Dispose() } catch { }
}

function Pump-Queue {
    # 1) 先推进所有并行中的任务，跑完的从运行列表里摘掉
    $done = @()
    foreach ($j in @($script:running)) {
        Update-Job $j
        if ($j['state'] -ne '下载中') { $done += $j }
    }
    foreach ($j in $done) { [void]$script:running.Remove($j) }

    # 2) 有空位就补新任务进去
    while ($script:running.Count -lt $script:maxParallel) {
        $next = $script:jobs | Where-Object { $_['state'] -eq '排队中' } | Select-Object -First 1
        if (-not $next) { break }
        if (Start-Job_Download $next) {
            [void]$script:running.Add($next)
            if ($script:running.Count -gt 1) {
                Write-Log ('并行中 ' + $script:running.Count + '/' + $script:maxParallel + ' 个任务同时下载') 'DarkGray'
            }
        } else { break }
    }
}

# ---------- HTTP ----------
$listener = New-Object System.Net.HttpListener
$prefix = 'http://127.0.0.1:' + $Port + '/'
$listener.Prefixes.Add($prefix)
try {
    $listener.Start()
} catch {
    Write-Host ''
    Write-Host ('端口 ' + $Port + ' 起不来：' + $_.Exception.Message) -ForegroundColor Red
    Write-Host '可能是已经开了一个抓取服务，或端口被别的程序占了。' -ForegroundColor Yellow
    Start-Sleep -Seconds 5
    exit 1
}

Write-Host ''
Write-Host '==================================================' -ForegroundColor Cyan
Write-Host '      网页视频抓取服务  （配合浏览器插件）' -ForegroundColor Cyan
Write-Host '==================================================' -ForegroundColor Cyan
Write-Host ('  监听: ' + $prefix) -ForegroundColor DarkGray
Write-Host ('  保存到: ' + $script:downloadDir) -ForegroundColor DarkGray
Write-Host ('  线程: ' + $script:threads + '   并行: ' + $script:maxParallel + ' 个任务   命名: ' + $script:nameMode) -ForegroundColor DarkGray
$ytOk = Test-Path -LiteralPath $script:ytdlp
$pxNow = Get-ProxyUrl
Write-Host ('  yt-dlp: ' + $(if ($ytOk) { '就绪（YouTube / X / Instagram / TikTok）' } else { '缺失，这类站点会失败' })) -ForegroundColor DarkGray
Write-Host ('  图片: ' + $(if (Test-Path -LiteralPath $script:imageWorker) { '就绪（网页图片 / X 帖内多图）' } else { '缺少 image_dl.ps1，图片任务会失败' })) -ForegroundColor DarkGray
$ckNow = Join-Path $root '配置\cookies.txt'
if ($cfg.Cookies -and ([string]$cfg.Cookies).Trim()) { $ckNow = ([string]$cfg.Cookies).Trim() }
Write-Host ('  登录态: ' + $(if (Test-Path -LiteralPath $ckNow) { '已启用 cookies.txt（X 受限内容可下载）' } else { '未配置 cookies.txt（X 成人/私密内容会报 No video）' })) -ForegroundColor DarkGray
Write-Host ('  代理: ' + $(if ($pxNow) { $pxNow } else { '未检测到（墙外站点可能失败）' })) -ForegroundColor DarkGray
Write-Host '  这个窗口不要关；关掉就等于停止抓取服务。' -ForegroundColor Yellow
Write-Host '==================================================' -ForegroundColor Cyan
Write-Host ''

function Write-Json($ctx, $obj, [int]$code = 200) {
    $json = ''
    try { $json = ($obj | ConvertTo-Json -Depth 6 -Compress) } catch { $json = '{"ok":false}' }
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    $ctx.Response.StatusCode = $code
    $ctx.Response.ContentType = 'application/json; charset=utf-8'
    $ctx.Response.Headers['Access-Control-Allow-Origin'] = '*'
    $ctx.Response.Headers['Access-Control-Allow-Headers'] = 'Content-Type'
    $ctx.Response.Headers['Access-Control-Allow-Methods'] = 'GET,POST,OPTIONS'
    $ctx.Response.Headers['Access-Control-Allow-Private-Network'] = 'true'
    $ctx.Response.Headers['Cache-Control'] = 'no-store'
    try { $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length); $ctx.Response.OutputStream.Close() } catch { }
}

function Read-Body($ctx) {
    try {
        $sr = New-Object System.IO.StreamReader($ctx.Request.InputStream, [System.Text.Encoding]::UTF8)
        return $sr.ReadToEnd()
    } catch { return '' }
}

function Send-Html($ctx, [string]$html) {
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($html)
    $ctx.Response.StatusCode = 200
    $ctx.Response.ContentType = 'text/html; charset=utf-8'
    $ctx.Response.Headers['Cache-Control'] = 'no-store'
    try { $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length); $ctx.Response.OutputStream.Close() } catch { }
}

# 找本机浏览器程序（Chrome 优先，其次 Edge）
function Find-BrowserExe([string]$which = 'any') {
    $chrome = @(
        (Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Google\Chrome\Application\chrome.exe'),
        (Join-Path $env:LOCALAPPDATA 'Google\Chrome\Application\chrome.exe')
    )
    $edge = @(
        (Join-Path ${env:ProgramFiles(x86)} 'Microsoft\Edge\Application\msedge.exe'),
        (Join-Path $env:ProgramFiles 'Microsoft\Edge\Application\msedge.exe')
    )
    if ($which -ne 'edge') { foreach ($p in $chrome) { if ($p -and (Test-Path -LiteralPath $p)) { return $p } } }
    if ($which -ne 'chrome') { foreach ($p in $edge) { if ($p -and (Test-Path -LiteralPath $p)) { return $p } } }
    return ''
}

# 检测浏览器里是否装了这个插件（扫 Chrome / Edge 的 Preferences，找 "视频图片下载 · M3U8 ..."）
function Get-PluginStatus {
    $info = @{ installed = $false; browser = ''; id = ''; name = ''; profile = ''; pluginPath = (Join-Path $root '抓取插件') }
    $bases = @(
        @{ name = 'Chrome'; path = (Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data') },
        @{ name = 'Edge'; path = (Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data') }
    )
    $hits = @()
    foreach ($b in $bases) {
        if (-not (Test-Path -LiteralPath $b.path)) { continue }
        $profDirs = @(Get-ChildItem -LiteralPath $b.path -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' })
        foreach ($d in $profDirs) {
            foreach ($fn in @('Secure Preferences', 'Preferences')) {
                $pfile = Join-Path $d.FullName $fn
                if (-not (Test-Path -LiteralPath $pfile)) { continue }
                try {
                    $fs = [System.IO.File]::Open($pfile, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
                    $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8)
                    $txt = $sr.ReadToEnd()
                    $sr.Close(); $fs.Close()
                    # 说明：以“加载已解压的扩展程序”装入的插件，Chrome 在 Secure Preferences 里只记录
                    # location=4 和本地 path（如 D:\...\悠悠下载器\抓取插件），没有 manifest/name 字段；
                    # 且中文路径有的是字面量、有的是 \uXXXX 转义，所以不做字符串预过滤，直接解析后按 path 判断
                    $j = $txt | ConvertFrom-Json
                    if (-not $j -or -not $j.extensions -or -not $j.extensions.settings) { continue }
                    foreach ($prop in $j.extensions.settings.PSObject.Properties) {
                        $e = $prop.Value
                        if (-not $e) { continue }
                        $nm = ''
                        if ($e.manifest -and $e.manifest.name) { $nm = [string]$e.manifest.name }
                        $pth = ''
                        if ($e.path) { $pth = [string]$e.path }
                        $isOurs = ($nm -match 'M3U8|视频图片下载') -or ($pth -match '抓取插件')
                        $enabled = $true; if ($e.disable_reasons -and @($e.disable_reasons).Count -gt 0) { $enabled = $false }; if ($e.state -eq 0) { $enabled = $false }
                        if ($isOurs) {
                            $hits += @{ browser = $b.name; profile = $d.Name; id = [string]$prop.Name; name = $nm; path = $pth; enabled = $enabled }
                        }
                    }
                } catch { }
            }
        }
    }
    if ($hits.Count -gt 0) {
        # 优先取已启用的；同等条件下优先 Chrome、优先路径就是本目录的
        $pick = $hits | Sort-Object @{ e = { $_.enabled }; Descending = $true }, @{ e = { $_.browser -eq 'Chrome' }; Descending = $true }, @{ e = { $_.path -eq $info.pluginPath }; Descending = $true } | Select-Object -First 1
        $info.installed = $true
        $info.enabled = [bool]$pick.enabled
        $info.browser = $pick.browser
        $info.id = $pick.id
        $info.name = $pick.name
        $info.profile = $pick.profile
        $info.installedPath = $pick.path
    }
    return $info
}
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

$async = $listener.BeginGetContext($null, $null)
while ($listener.IsListening) {
    try {
        if ($async -and $async.AsyncWaitHandle.WaitOne(180)) {
            $ctx = $listener.EndGetContext($async)
            $async = $listener.BeginGetContext($null, $null)

            $path = $ctx.Request.Url.AbsolutePath.ToLower()
            $method = $ctx.Request.HttpMethod.ToUpper()

            if ($method -eq 'OPTIONS') {
                $ctx.Response.StatusCode = 204
                $ctx.Response.Headers['Access-Control-Allow-Origin'] = '*'
                $ctx.Response.Headers['Access-Control-Allow-Headers'] = 'Content-Type'
                $ctx.Response.Headers['Access-Control-Allow-Methods'] = 'GET,POST,OPTIONS'
                # Chrome 的「私有网络访问」校验：扩展访问 127.0.0.1 必须回这个头
                $ctx.Response.Headers['Access-Control-Allow-Private-Network'] = 'true'
                $ctx.Response.Headers['Access-Control-Max-Age'] = '600'
                try { $ctx.Response.OutputStream.Close() } catch { }

            } elseif ($path -eq '/' -or $path -eq '/panel' -or $path -eq '/index.html') {
                $htmlPath = Join-Path $scriptDir 'panel.html'
                if (Test-Path -LiteralPath $htmlPath) {
                    Send-Html $ctx ([System.IO.File]::ReadAllText($htmlPath, [System.Text.Encoding]::UTF8))
                } else {
                    Write-Json $ctx @{ ok = $false; error = 'panel.html 不存在' } 404
                }

            } elseif ($path -eq '/plugin-status') {
                Write-Json $ctx (Get-PluginStatus)

            } elseif ($path -eq '/open-extensions') {
                # Chrome 不允许命令行直接打开 chrome:// 页面，这里改成把地址复制到剪贴板，用户粘到地址栏回车即可
                $ok = $false
                try { Set-Clipboard -Value 'chrome://extensions/'; $ok = $true } catch { }
                Write-Json $ctx @{ ok = $ok; copied = $ok }
            } elseif ($path -eq '/launch-tool') {
                $body = Read-Body $ctx
                $req = $null
                try { $req = $body | ConvertFrom-Json } catch { }
                $tool = ''
                if ($req -and $req.tool) { $tool = [string]$req.tool }
                $map = @{ manual = '备用入口\下载视频.bat'; ins = '备用入口\INS下载.bat'; x = '备用入口\X下载.bat'; menu = '高级菜单.cmd' }
                $file = $map[$tool]
                $full = ''
                if ($file) { $full = Join-Path $root $file }
                if ($full -and (Test-Path -LiteralPath $full)) {
                    try { Start-Process -FilePath $full -WorkingDirectory $root }
                    catch { Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $full + '"')) -WorkingDirectory $root }
                    Write-Json $ctx @{ ok = $true }
                } else {
                    Write-Json $ctx @{ ok = $false; error = '找不到入口: ' + $tool } 400
                }

            } elseif ($path -eq '/ping') {
                Write-Json $ctx @{ ok = $true; dir = $script:downloadDir; port = $Port; running = ($script:running.Count -gt 0); active = $script:running.Count; parallel = $script:maxParallel; queue = @($script:jobs | Where-Object { $_['state'] -eq '排队中' }).Count; ytdlp = (Test-Path -LiteralPath $script:ytdlp); proxy = (Get-ProxyUrl) }

            } elseif ($path -eq '/add') {
                $body = Read-Body $ctx
                $req = $null
                try { $req = $body | ConvertFrom-Json } catch { }
                if (-not $req -or -not $req.url) {
                    Write-Json $ctx @{ ok = $false; error = '没有收到视频地址' } 400
                } else {
                    $kind = [string]$req.kind
                    if (-not $kind) {
                        $lu = ([string]$req.url).ToLower()
                        if ($lu -match 'pbs\.twimg\.com/media/' -or $lu -match '\.(jpg|jpeg|png|webp|gif|avif|heic|bmp)(\?|#|$)') { $kind = 'IMG' }
                    }
                    if (-not $kind -and (Test-NeedsExtractor ([string]$req.url))) { $kind = 'YTDLP' }

                    # X：单条帖子交给 yt-dlp；主页 / 点赞页 / 媒体页交给 x_dl.ps1 批量抓
                    $xReject = ''
                    if (Test-IsXUrl ([string]$req.url)) {
                        if (Test-IsXStatus ([string]$req.url)) {
                            if (-not $kind) { $kind = 'YTDLP' }
                        } elseif (Test-IsXBatchPage ([string]$req.url)) {
                            $kind = 'XDL'
                        } else {
                            $xReject = '这个 X 页面不支持下载，请打开具体帖子、博主主页或点赞页再点下载。'
                        }
                    }

                    if ($xReject) {
                        Write-Log ('拒绝 ' + [string]$req.url + '  ' + $xReject) 'Yellow'
                        Write-Json $ctx @{ ok = $false; error = $xReject } 400
                    } else {
                        $imgs = @()
                        if ($req.images) { foreach ($iu in @($req.images)) { if ($iu -and ([string]$iu).Trim()) { $imgs += ([string]$iu).Trim() } } }
                        $job = New-Job ([string]$req.url) ([string]$req.title) ([string]$req.pageUrl) ([string]$req.cookie) ([string]$req.ua) $kind $imgs
                        Write-Log ('收到 ' + $job.id + '  ' + $job.url) 'DarkCyan'
                        Write-Json $ctx @{ ok = $true; id = $job.id; name = $job.saveName; dir = $script:downloadDir }
                    }
                }

            } elseif ($path -eq '/status') {
                $arr = @()
                foreach ($j in $script:jobs) {
                    $arr += @{
                        id = $j['id']; title = $j['title']; url = $j['url']; state = $j['state']
                        percent = $j['percent']; speed = $j['speed']; size = $j['size']
                        file = $j['file']; name = $j['saveName']; msg = $j['msg']
                        addedAt = $j['addedAt']; endedAt = $j['endedAt']
                    }
                }
                $last = $script:jobs | Select-Object -Last 1
                $runs = @($script:running)
                $stat = @{ jobs = $arr; dir = $script:downloadDir; queue = @($script:jobs | Where-Object { $_['state'] -eq '排队中' }).Count; active = $runs.Count; parallel = $script:maxParallel }
                if ($runs.Count -eq 1) {
                    $stat['now'] = @{ id = $runs[0]['id']; percent = $runs[0]['percent']; speed = $runs[0]['speed']; size = $runs[0]['size']; name = $runs[0]['saveName'] }
                } elseif ($runs.Count -gt 1) {
                    # 多个任务并行：面板只显示一行，所以给一个合计视图
                    $sumMB = 0.0
                    $per = 0.0
                    $detail = @()
                    foreach ($j in $runs) {
                        if ($j['speed']) {
                            $m = [regex]::Match([string]$j['speed'], '([\d.]+)\s*(GB|MB)')
                            if ($m.Success) {
                                $v = [double]$m.Groups[1].Value
                                if ($m.Groups[2].Value -eq 'GB') { $v = $v * 1024 }
                                $sumMB += $v
                            }
                        }
                        $per += [double]$j['percent']
                        $detail += @{ id = $j['id']; name = $j['saveName']; percent = $j['percent']; speed = $j['speed']; size = $j['size'] }
                    }
                    $per = [math]::Round($per / $runs.Count, 1)
                    $sp = ''
                    if ($sumMB -gt 0) {
                        $sp = if ($sumMB -ge 10) { ([math]::Round($sumMB, 1)).ToString() + ' MB/s' } else { ([math]::Round($sumMB, 2)).ToString() + ' MB/s' }
                    }
                    $stat['now'] = @{ id = ''; percent = $per; speed = $sp; size = ''; name = ('并行 ' + $runs.Count + ' 个任务') }
                    $stat['nows'] = $detail
                }
                Write-Json $ctx $stat

            } elseif ($path -eq '/open') {
                try { Start-Process -FilePath $script:downloadDir } catch { }
                Write-Json $ctx @{ ok = $true; dir = $script:downloadDir }

            } elseif ($path -eq '/setdir') {
                $body = Read-Body $ctx
                $req = $null
                try { $req = $body | ConvertFrom-Json } catch { }
                $newDir = ''
                if ($req -and $req.dir) { $newDir = ([string]$req.dir).Trim().Trim('"') }
                if (-not $newDir) {
                    Write-Json $ctx @{ ok = $false; error = '目录为空' } 400
                } else {
                    try {
                        New-Item -ItemType Directory -Force -Path $newDir | Out-Null
                        if (Test-Path -LiteralPath $newDir) {
                            $script:downloadDir = (Resolve-Path -LiteralPath $newDir).Path
                            Save-Config
                            Write-Log ('下载目录改为 ' + $script:downloadDir) 'Yellow'
                            Write-Json $ctx @{ ok = $true; dir = $script:downloadDir }
                        } else {
                            Write-Json $ctx @{ ok = $false; error = '目录建不出来' } 400
                        }
                    } catch {
                        Write-Json $ctx @{ ok = $false; error = $_.Exception.Message } 400
                    }
                }

            } elseif ($path -eq '/pickdir') {
                # 弹系统"选择文件夹"对话框（用独立 STA 进程，避免主线程 MTA 弹不出来）
                $picked = ''
                try {
                    $helper = Join-Path $scriptDir 'pickdir.ps1'
                    if (Test-Path -LiteralPath $helper) {
                        $tmpOut = Join-Path $env:TEMP ('pickdir_' + [guid]::NewGuid().ToString('N') + '.txt')
                        $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
                        $psArgs = @('-STA', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $helper + '"'),
                                  '-Start', ('"' + $script:downloadDir + '"'), '-Out', ('"' + $tmpOut + '"'))
                        Start-Process -FilePath $psExe -ArgumentList $psArgs -Wait | Out-Null
                        if (Test-Path -LiteralPath $tmpOut) {
                            $picked = ([System.IO.File]::ReadAllText($tmpOut)).Trim()
                            Remove-Item -LiteralPath $tmpOut -Force -ErrorAction SilentlyContinue
                        }
                    }
                } catch { }
                if ($picked) {
                    try {
                        New-Item -ItemType Directory -Force -Path $picked | Out-Null
                        $script:downloadDir = (Resolve-Path -LiteralPath $picked).Path
                        Save-Config
                        Write-Log ('下载目录改为 ' + $script:downloadDir) 'Yellow'
                        Write-Json $ctx @{ ok = $true; dir = $script:downloadDir }
                    } catch {
                        Write-Json $ctx @{ ok = $false; error = $_.Exception.Message } 400
                    }
                } else {
                    Write-Json $ctx @{ ok = $false; error = '没有选择目录（或缺少 pickdir.ps1）' } 400
                }

            } elseif ($path -eq '/clear') {
                $left = New-Object System.Collections.ArrayList
                foreach ($j in $script:jobs) {
                    if ($j['state'] -eq '排队中' -or $j['state'] -eq '下载中') { [void]$left.Add($j) }
                }
                $script:jobs = $left
                Write-Json $ctx @{ ok = $true }

            } elseif ($path -eq '/quit') {
                Write-Json $ctx @{ ok = $true }
                Write-Log '收到退出指令，服务停止' 'Yellow'
                break

            } else {
                Write-Json $ctx @{ ok = $false; error = 'unknown' } 404
            }
        }
    } catch {
        # 单个请求出错不影响服务，但必须留下痕迹，方便排查
        try {
            $em = $_.Exception.ToString()
            Write-Host ('[!] 请求处理出错: ' + $_.Exception.Message) -ForegroundColor DarkRed
            [System.IO.File]::AppendAllText($script:logFile, ('[ERR] ' + $em + "`r`n"), [System.Text.UTF8Encoding]::new($true))
        } catch { }
        # 出错后把接收器重新挂上，否则服务就再也收不到请求了
        try { if (-not $async -or $async.IsCompleted) { $async = $listener.BeginGetContext($null, $null) } } catch { }
    }
    try { Pump-Queue } catch { }
}

try { $listener.Stop(); $listener.Close() } catch { }
Write-Log '服务已退出（窗口被关闭 / 收到退出指令 / 异常终止）' 'Yellow'
if ($script:running.Count -gt 0) {
    foreach ($j in @($script:running)) { if ($j['proc']) { try { $j['proc'].Kill() } catch { } } }
}
Write-Host ''
Write-Host '  抓取服务已停止。' -ForegroundColor Yellow
Start-Sleep -Seconds 2
