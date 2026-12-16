param(
    [Parameter(Mandatory = $true)][string]$RequestFile
)

# 图片下载子进程：由 sniff_server.ps1 拉起，参数是一个 JSON 请求文件
# 支持单张、以及一条帖子里的多张（多张按 _2 _3 递增命名）
$ErrorActionPreference = 'Stop'

function Write-Err([string]$s) { [Console]::Error.WriteLine($s) }

try {
    $json = [IO.File]::ReadAllText($RequestFile, [Text.Encoding]::UTF8)
    $req = $json | ConvertFrom-Json
} catch {
    Write-Err ('ERROR: bad request ' + $_.Exception.Message)
    exit 2
}

$urls = @()
if ($req.urls) { foreach ($u in @($req.urls)) { if ($u -and ([string]$u).Trim()) { $urls += ([string]$u).Trim() } } }
if ($urls.Count -eq 0 -and $req.url) { $urls = @(([string]$req.url).Trim()) }
if ($urls.Count -eq 0) { Write-Err 'ERROR: no image url'; exit 2 }

# X/Twitter 的图片地址缺少 format 时会 404；这里兜底补齐，兼容旧插件传来的地址
for ($i = 0; $i -lt $urls.Count; $i++) {
    $u = [string]$urls[$i]
    if ($u -match '^https?://pbs\.twimg\.com/media/' -and $u -notmatch '[?&]format=') {
        if ($u.Contains('?')) { $urls[$i] = $u + '&format=jpg' }
        else { $urls[$i] = $u + '?format=jpg' }
    }
}

$dir = [string]$req.dir
if (-not $dir) { $dir = (Get-Location).Path }
if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }

$saveName = [string]$req.saveName
if (-not $saveName) { $saveName = 'image_' + (Get-Date -Format 'HHmmss') }
$saveName = $saveName -replace '[\\/:*?"<>|]', ' '

$ua = [string]$req.ua
if (-not $ua) { $ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36' }
$referer = [string]$req.referer
$cookie = [string]$req.cookie
if ($cookie) { $cookie = ($cookie -replace "[`r`n]", ' ').Trim() }
if ($cookie.Length -gt 6000) { $cookie = $cookie.Substring(0, 6000) }
$proxy = [string]$req.proxy

try { Add-Type -AssemblyName System.Net.Http } catch { }

$handler = New-Object System.Net.Http.HttpClientHandler
$handler.AllowAutoRedirect = $true
if ($proxy) {
    $wp = New-Object System.Net.WebProxy($proxy)
    $handler.Proxy = $wp
    $handler.UseProxy = $true
}
$client = New-Object System.Net.Http.HttpClient($handler)
$client.Timeout = [TimeSpan]::FromMinutes(10)

function New-Req([string]$method, [string]$u) {
    $m = if ($method -eq 'Head') { [System.Net.Http.HttpMethod]::Head } else { [System.Net.Http.HttpMethod]::Get }
    $rm = New-Object System.Net.Http.HttpRequestMessage($m, $u)
    [void]$rm.Headers.TryAddWithoutValidation('User-Agent', $ua)
    [void]$rm.Headers.TryAddWithoutValidation('Accept', 'image/avif,image/webp,image/png,image/jpeg,image/*;q=0.8,*/*;q=0.5')
    if ($referer) { [void]$rm.Headers.TryAddWithoutValidation('Referer', $referer) }
    if ($cookie) { [void]$rm.Headers.TryAddWithoutValidation('Cookie', $cookie) }
    return $rm
}

function Get-ExtByType([string]$ct) {
    if (-not $ct) { return '' }
    $ct = ($ct -split ';')[0].Trim().ToLower()
    switch ($ct) {
        'image/jpeg' { return '.jpg' }
        'image/jpg' { return '.jpg' }
        'image/png' { return '.png' }
        'image/webp' { return '.webp' }
        'image/gif' { return '.gif' }
        'image/avif' { return '.avif' }
        'image/heic' { return '.heic' }
        'image/bmp' { return '.bmp' }
    }
    return ''
}

function Get-ExtByUrl([string]$u) {
    try {
        $p = ([Uri]$u).AbsolutePath
        $e = [IO.Path]::GetExtension($p)
        if ($e -and $e.Length -le 6) {
            $e = $e.ToLower()
            if ($e -in @('.jpg', '.jpeg', '.png', '.webp', '.gif', '.avif', '.heic', '.bmp')) {
                if ($e -eq '.jpeg') { return '.jpg' }
                return $e
            }
        }
    } catch { }
    return ''
}

function Get-Target([string]$base, [string]$ext) {
    $path = Join-Path $dir ($base + $ext)
    if (-not (Test-Path -LiteralPath $path)) { return $path }
    $i = 2
    while ($true) {
        $path = Join-Path $dir ($base + '_' + $i + $ext)
        if (-not (Test-Path -LiteralPath $path)) { return $path }
        $i++
    }
}

# 先探一下总大小（失败不影响下载）
$lengths = New-Object 'System.Collections.Generic.List[long]'
for ($i = 0; $i -lt $urls.Count; $i++) { [void]$lengths.Add(0L) }
for ($i = 0; $i -lt $urls.Count; $i++) {
    try {
        $rm = New-Req 'Head' $urls[$i]
        $rs = $client.SendAsync($rm, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
        if ($rs.IsSuccessStatusCode -and $rs.Content.Headers.ContentLength) { $lengths[$i] = [long]$rs.Content.Headers.ContentLength }
        $rs.Dispose()
    } catch { }
}
$totalLen = 0L
foreach ($l in $lengths) { $totalLen += $l }

$okCount = 0
$failCount = 0
$bytesDone = 0L
$swAll = [Diagnostics.Stopwatch]::StartNew()
$lastPrint = [Diagnostics.Stopwatch]::StartNew()

for ($i = 0; $i -lt $urls.Count; $i++) {
    $u = $urls[$i]
    $base = if ($i -eq 0) { $saveName } else { $saveName + '_' + ($i + 1) }
    $resp = $null
    $fs = $null
    $part = $null
    try {
        $rm = New-Req 'Get' $u
        $resp = $client.SendAsync($rm, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
        if (-not $resp.IsSuccessStatusCode) {
            $code = [int]$resp.StatusCode
            Write-Err ('ERROR: HTTP ' + $code + ' for ' + $u)
            $resp.Dispose()
            $failCount++
            continue
        }
        $ct = [string]$resp.Content.Headers.ContentType
        $ext = Get-ExtByType $ct
        if (-not $ext) { $ext = Get-ExtByUrl $u }
        if (-not $ext) { $ext = '.jpg' }
        if ($ct -and -not ($ct.ToLower().StartsWith('image/'))) {
            Write-Err ('ERROR: not an image (' + $ct + ') ' + $u)
            $resp.Dispose()
            $failCount++
            continue
        }

        $outPath = Get-Target $base $ext
        $part = $outPath + '.part'
        $fs = New-Object System.IO.FileStream($part, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::None)
        $stream = $resp.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
        $lenCur = 0L
        if ($resp.Content.Headers.ContentLength) { $lenCur = [long]$resp.Content.Headers.ContentLength }
        $buf = New-Object byte[] 65536
        $readCur = 0L
        while (($n = $stream.Read($buf, 0, $buf.Length)) -gt 0) {
            $fs.Write($buf, 0, $n)
            $readCur += $n
            if ($lastPrint.Elapsed.TotalMilliseconds -ge 180) {
                $lastPrint.Restart()
                $done = $bytesDone + $readCur
                $pct = 0.0
                if ($totalLen -gt 0) { $pct = [double]$done / [double]$totalLen * 100 } else { $pct = [double]($i + 1) / [double]$urls.Count * 100 }
                if ($pct -gt 99.9) { $pct = 99.9 }
                $secs = [Math]::Max($swAll.Elapsed.TotalSeconds, 0.001)
                $speed = ($done / 1MB) / $secs
                $line = [string]::Format([Globalization.CultureInfo]::InvariantCulture, 'FILE {0}/{1} {2}%  TOTAL {3}%  {4}MB/{5}MB  {6}MBps', ($i + 1), $urls.Count, [math]::Round($readCur / [Math]::Max($lenCur, 1) * 100, 1), [math]::Round($pct, 1), [math]::Round($done / 1MB, 2), [math]::Round($totalLen / 1MB, 2), [math]::Round($speed, 2))
                Write-Host $line
            }
        }
        $fs.Dispose()
        $fs = $null
        $stream.Dispose()
        $resp.Dispose()
        $resp = $null
        Move-Item -LiteralPath $part -Destination $outPath -Force
        $bytesDone += $readCur
        $okCount++
        Write-Host ('SAVED ' + [IO.Path]::GetFileName($outPath))
    } catch {
        if ($fs) { try { $fs.Dispose() } catch { } }
        if ($resp) { try { $resp.Dispose() } catch { } }
        try { if ($part -and (Test-Path -LiteralPath $part)) { Remove-Item -LiteralPath $part -Force } } catch { }
        Write-Err ('ERROR: ' + $_.Exception.Message + ' ' + $u)
        $failCount++
    }
}

$pctEnd = 100
$secsAll = [Math]::Max($swAll.Elapsed.TotalSeconds, 0.001)
$spEnd = ($bytesDone / 1MB) / $secsAll
$endLine = [string]::Format([Globalization.CultureInfo]::InvariantCulture, 'TOTAL {0}%  {1}MB/{2}MB  {3}MBps', $pctEnd, [math]::Round($bytesDone / 1MB, 2), [math]::Round([Math]::Max($bytesDone, $totalLen) / 1MB, 2), [math]::Round($spEnd, 2))
Write-Host $endLine

if ($okCount -eq 0) { exit 1 }
if ($failCount -gt 0) { Write-Host ('WARN failed ' + $failCount + ' of ' + $urls.Count) }
exit 0
