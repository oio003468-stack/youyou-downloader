param(
    [string]$Url = '',
    [string]$SaveDir = '',
    [int]$Type = 0,
    [int]$Login = 0,
    [string]$CookieFile = '',
    [string]$Proxy = '',
    [int]$Limit = -1,
    [switch]$Meta,
    [switch]$SkipNetCheck,
    [switch]$DryRun
)

$ErrorActionPreference = 'Continue'

$script:Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:Exe = Join-Path $script:Root '_tools\gallery-dl.exe'
$script:SettingsPath = Join-Path $script:Root 'ins_settings.json'
$script:DefaultCookie = Join-Path $script:Root 'ins_cookies.txt'
$script:LatestUrl = 'https://codeberg.org/mikf/gallery-dl/releases/download/latest/gallery-dl.exe'
$script:Interactive = [string]::IsNullOrWhiteSpace($Url)

$defaultLogin = 1
if (Test-Path -LiteralPath $script:DefaultCookie) { $defaultLogin = 4 }

$appProxy = ''
$appConfig = Join-Path $script:Root 'config.json'
if (Test-Path -LiteralPath $appConfig) {
    try {
        $cfg = Get-Content -LiteralPath $appConfig -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($cfg.PSObject.Properties.Name -contains 'Proxy' -and $cfg.Proxy) { $appProxy = [string]$cfg.Proxy }
    } catch { }
}

$script:Settings = [ordered]@{
    SaveDir    = 'output'
    Proxy      = $appProxy
    Login      = $defaultLogin
    CookieFile = 'ins_cookies.txt'
    Type       = 1
    Meta       = $false
    Limit      = 0
}

function Import-Settings {
    if (-not (Test-Path -LiteralPath $script:SettingsPath)) { return }
    try {
        $raw = Get-Content -LiteralPath $script:SettingsPath -Raw -Encoding UTF8
        if ([string]::IsNullOrWhiteSpace($raw)) { return }
        $obj = $raw | ConvertFrom-Json
        $names = $obj.PSObject.Properties.Name
        if (($names -contains 'SaveDir') -and $obj.SaveDir) { $script:Settings.SaveDir = [string]$obj.SaveDir }
        if ($names -contains 'Proxy') { $script:Settings.Proxy = [string]$obj.Proxy }
        if ($names -contains 'Login') { $script:Settings.Login = [int]$obj.Login }
        if ($names -contains 'CookieFile') { $script:Settings.CookieFile = [string]$obj.CookieFile }
        if ($names -contains 'Type') { $script:Settings.Type = [int]$obj.Type }
        if ($names -contains 'Meta') { $script:Settings.Meta = [bool]$obj.Meta }
        if ($names -contains 'Limit') { $script:Settings.Limit = [int]$obj.Limit }
    } catch {
    }
}

function Save-Settings {
    try {
        $json = $script:Settings | ConvertTo-Json
        Set-Content -LiteralPath $script:SettingsPath -Value $json -Encoding UTF8
        return $true
    } catch {
        Write-Host ("  保存设置失败：{0}" -f $_.Exception.Message) -ForegroundColor Red
        return $false
    }
}

function Test-InstagramCookies {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path)) { return $false }
    try {
        $names = Get-Content -LiteralPath $Path -Encoding UTF8 -ErrorAction Stop |
                 Where-Object { $_ -and -not $_.StartsWith('#') } |
                 ForEach-Object { ($_ -split "`t")[5] }
        return ($names -contains 'sessionid' -and $names -contains 'ds_user_id')
    } catch {
        return $false
    }
}

function Get-SaveDirPath {
    $p = [string]$script:Settings.SaveDir
    if ([string]::IsNullOrWhiteSpace($p)) { $p = 'output' }
    $p = $p.Trim()
    $p = $p.Trim([char]'"')
    if ([System.IO.Path]::IsPathRooted($p)) { return $p }
    return (Join-Path $script:Root $p)
}

function Get-CookiePath {
    $p = [string]$script:Settings.CookieFile
    if ([string]::IsNullOrWhiteSpace($p)) { return '' }
    $p = $p.Trim().Trim([char]'"')
    if ([System.IO.Path]::IsPathRooted($p)) { return $p }
    return (Join-Path $script:Root $p)
}

function Get-LoginName {
    param([int]$Value)
    switch ($Value) {
        1 { return 'Firefox 登录状态' }
        2 { return 'Chrome 登录状态' }
        3 { return 'Edge 登录状态' }
        4 { return 'cookies.txt 文件' }
        5 { return '不登录' }
        default { return 'Firefox 登录状态' }
    }
}

function Get-TypeName {
    param([int]$Value)
    switch ($Value) {
        2 { return '仅图片' }
        3 { return '仅视频' }
        default { return '全部：图片 + 视频 + Reels + 多图' }
    }
}

function Show-Header {
    Clear-Host
    try { $Host.UI.RawUI.WindowTitle = 'Instagram 博主下载 · M3U8 下载器' } catch { }
    Write-Host ('=' * 62) -ForegroundColor DarkCyan
    Write-Host '          Instagram 博主下载（M3U8 下载器）' -ForegroundColor Cyan
    Write-Host ('=' * 62) -ForegroundColor DarkCyan
    Write-Host ("  保存目录：{0}\instagram" -f (Get-SaveDirPath))
    Write-Host ("  登录方式：{0}" -f (Get-LoginName $script:Settings.Login))
    Write-Host ("  下载内容：{0}" -f (Get-TypeName $script:Settings.Type))
    if ($script:Settings.Proxy) {
        Write-Host ("  代理地址：{0}" -f $script:Settings.Proxy)
    } else {
        Write-Host '  代理地址：未单独设置'
    }
    if ($script:Settings.Limit -gt 0) {
        Write-Host ("  数量限制：最近 {0} 条" -f $script:Settings.Limit)
    } else {
        Write-Host '  数量限制：全部'
    }
    Write-Host ('=' * 62) -ForegroundColor DarkCyan
}

function Resolve-TargetUrl {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    $t = $Text.Trim()
    if ($t.StartsWith('@')) { $t = $t.Substring(1) }
    if ([string]::IsNullOrWhiteSpace($t)) { return $null }
    if ($t -match '\s') { return $null }
    if ($t -match 'instagram\.com') {
        if ($t -notmatch '^https?://') { $t = 'https://' + $t }
        try {
            $u = [Uri]$t
            if ($u.Host -match '(^|\.)instagram\.com$') {
                $seg = $u.AbsolutePath.Trim('/')
                if ($seg -match '^[A-Za-z0-9._]+$') {
                    return ("https://www.instagram.com/{0}/" -f $seg)
                }
            }
        } catch { }
        return $t
    }
    if ($t -match '[/\\:]') { return $null }
    if ($t -notmatch '^[A-Za-z0-9._]{1,30}$') { return $null }
    return ("https://www.instagram.com/{0}/" -f $t)
}

function Get-ProfileUsername {
    param([string]$Url)
    try {
        $u = [Uri]$Url
        if ($u.Host -notmatch '(^|\.)instagram\.com$') { return $null }
        $seg = $u.AbsolutePath.Trim('/').Split('/', [StringSplitOptions]::RemoveEmptyEntries)
        if ($seg.Count -ne 1) { return $null }
        if ($seg[0] -in @('p', 'reel', 'reels', 'tv', 'stories', 'explore', 'accounts', 'direct', 'about', 'developer', 'legal')) { return $null }
        if ($seg[0] -notmatch '^[A-Za-z0-9._]+$') { return $null }
        return $seg[0]
    } catch {
        return $null
    }
}

function Ensure-Core {
    if (Test-Path -LiteralPath $script:Exe) { return $true }
    Write-Host ''
    Write-Host '  首次运行：正在下载下载内核 gallery-dl（约 22MB），请稍候...' -ForegroundColor Yellow
    $toolDir = Split-Path -Parent $script:Exe
    if (-not (Test-Path -LiteralPath $toolDir)) { New-Item -ItemType Directory -Path $toolDir -Force | Out-Null }
    $ok = $false
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        $curlArgs = @('-L', '--fail', '--ssl-no-revoke', '--retry', '2', '--connect-timeout', '20', '-o', $script:Exe)
        if ($script:Settings.Proxy) { $curlArgs += @('--proxy', [string]$script:Settings.Proxy) }
        $curlArgs += $script:LatestUrl
        & curl.exe @curlArgs 2>&1 | Out-Null
        $ok = Test-Path -LiteralPath $script:Exe
    }
    if (-not $ok) {
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $req = @{ Uri = $script:LatestUrl; OutFile = $script:Exe; UseBasicParsing = $true }
            if ($script:Settings.Proxy) { $req['Proxy'] = [string]$script:Settings.Proxy }
            Invoke-WebRequest @req | Out-Null
            $ok = Test-Path -LiteralPath $script:Exe
        } catch {
            $ok = $false
        }
    }
    if ($ok) {
        $len = (Get-Item -LiteralPath $script:Exe).Length
        if ($len -lt 5000000) {
            Remove-Item -LiteralPath $script:Exe -Force -ErrorAction SilentlyContinue
            $ok = $false
        }
    }
    if ($ok) {
        Write-Host '  内核下载完成。' -ForegroundColor Green
    } else {
        Write-Host '  内核下载失败，请检查网络或代理。' -ForegroundColor Red
    }
    return $ok
}

function Update-Core {
    if (-not (Test-Path -LiteralPath $script:Exe)) { return (Ensure-Core) }
    Write-Host ''
    Write-Host '  当前版本：'
    & $script:Exe --version | Out-Host
    Write-Host ''
    Write-Host '  正在获取最新版内核...' -ForegroundColor Yellow
    $new = $script:Exe + '.new'
    if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new -Force -ErrorAction SilentlyContinue }
    $ok = $false
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        $curlArgs = @('-L', '--fail', '--ssl-no-revoke', '--retry', '2', '--connect-timeout', '20', '-o', $new)
        if ($script:Settings.Proxy) { $curlArgs += @('--proxy', [string]$script:Settings.Proxy) }
        $curlArgs += $script:LatestUrl
        & curl.exe @curlArgs 2>&1 | Out-Null
        $ok = Test-Path -LiteralPath $new
    }
    if (-not $ok) {
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $req = @{ Uri = $script:LatestUrl; OutFile = $new; UseBasicParsing = $true }
            if ($script:Settings.Proxy) { $req['Proxy'] = [string]$script:Settings.Proxy }
            Invoke-WebRequest @req | Out-Null
            $ok = Test-Path -LiteralPath $new
        } catch {
            $ok = $false
        }
    }
    if (-not $ok) {
        Write-Host '  下载失败，保留旧版本。' -ForegroundColor Red
        return $false
    }
    $len = (Get-Item -LiteralPath $new).Length
    if ($len -lt 5000000) {
        Remove-Item -LiteralPath $new -Force -ErrorAction SilentlyContinue
        Write-Host '  下载文件不完整，保留旧版本。' -ForegroundColor Red
        return $false
    }
    Move-Item -LiteralPath $new -Destination $script:Exe -Force
    Write-Host '  更新完成，当前版本：' -ForegroundColor Green
    & $script:Exe --version | Out-Host
    return $true
}

function Find-LocalProxy {
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if (-not $curl) { return $null }
    foreach ($port in @(7897, 7890, 7891, 10808, 10809, 1080, 8888, 8080)) {
        $candidate = "http://127.0.0.1:$port"
        $curlArgs = @('-s', '-o', 'NUL', '--connect-timeout', '3', '--max-time', '6', '--ssl-no-revoke', '--proxy', $candidate, 'https://www.instagram.com/')
        & curl.exe @curlArgs 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) { return $candidate }
    }
    return $null
}

function Test-UrlWithProxy {
    param([string]$ProxyUrl)
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if (-not $curl) { return $null }
    $curlArgs = @('-s', '-o', 'NUL', '--connect-timeout', '6', '--max-time', '12', '--ssl-no-revoke')
    if ($ProxyUrl) { $curlArgs += @('--proxy', $ProxyUrl) }
    $curlArgs += 'https://www.instagram.com/'
    & curl.exe @curlArgs 2>$null | Out-Null
    return ($LASTEXITCODE -eq 0)
}

function Test-InstagramConnection {
    if ($SkipNetCheck) { return $true }
    Write-Host ''
    if ($script:Settings.Proxy) {
        Write-Host ("  正在检测代理 {0} ..." -f $script:Settings.Proxy) -NoNewline
        $ok = Test-UrlWithProxy ([string]$script:Settings.Proxy)
        if ($ok) {
            Write-Host ' 正常' -ForegroundColor Green
            return $true
        }
        Write-Host ' 不可用' -ForegroundColor Yellow
    } else {
        Write-Host '  正在检测 Instagram 直连...' -NoNewline
        $ok = Test-UrlWithProxy $null
        if ($ok) {
            Write-Host ' 正常' -ForegroundColor Green
            return $true
        }
        Write-Host ' 失败' -ForegroundColor Yellow
    }
    Write-Host '  正在检测本机代理...' -NoNewline
    $found = Find-LocalProxy
    if ($found) {
        $script:Settings.Proxy = $found
        Save-Settings | Out-Null
        Write-Host (" 已自动使用 {0}" -f $found) -ForegroundColor Green
        return $true
    }
    Write-Host ' 未找到' -ForegroundColor Yellow
    return $false
}

function Invoke-DownloadFlow {
    param([string]$Target)

    if ($script:Settings.Login -eq 4) {
        $ck = Get-CookiePath
        if ([string]::IsNullOrWhiteSpace($ck) -or -not (Test-Path -LiteralPath $ck)) {
            Write-Host ''
            Write-Host '  [错误] cookies.txt 未设置或文件不存在。' -ForegroundColor Red
            Write-Host '         请输入 s 进入设置，填写 cookies.txt 的完整路径。'
            return 2
        }
    }

    if (-not (Test-InstagramConnection)) {
        Write-Host ''
        Write-Host '  [警告] 无法连接 instagram.com，可能是网络不通或需要代理。' -ForegroundColor Yellow
        if ($script:Settings.Proxy) {
            Write-Host ("         当前代理：{0}，请确认代理软件已启动、端口正确。" -f $script:Settings.Proxy)
        } else {
            Write-Host '         建议在设置里填写本机代理，例如 http://127.0.0.1:7890，'
            Write-Host '         或开启代理软件的全局 / TUN 模式。'
        }
        if ($script:Interactive) {
            $go = Read-Host '  仍要尝试下载吗？[y/N]'
            if ($go -notmatch '^[yY]') { return 3 }
        } else {
            return 3
        }
    }

    $dir = Get-SaveDirPath
    if (-not (Test-Path -LiteralPath $dir)) {
        try {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        } catch {
            Write-Host ("  [错误] 无法创建保存目录：{0}" -f $dir) -ForegroundColor Red
            return 4
        }
    }
    $instagramDir = Join-Path $dir 'instagram'
    if (-not (Test-Path -LiteralPath $instagramDir)) { New-Item -ItemType Directory -Path $instagramDir -Force | Out-Null }
    $cacheFile = Join-Path (Split-Path -Parent $script:Exe) 'cache.sqlite3'
    $archive = Join-Path $instagramDir 'archive.sqlite3'
    $failedFile = Join-Path $instagramDir 'failed_urls.txt'
    $logDir = Join-Path $instagramDir 'logs'
    if (-not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
    $logFile = Join-Path $logDir ('run-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.log')

    $gargs = @(
        '--config-ignore'
        '--cache-file', $cacheFile
        '-d', $dir
        '--filename', '{date:%Y-%m-%d}_{shortcode}_{num:02}.{extension}'
        '--windows-filenames'
        '--sleep-request', '3-6'
        '--http-timeout', '30'
        '--retries', '4'
        '--download-archive', $archive
        '--error-file', $failedFile
    )

    switch ($script:Settings.Type) {
        2 { $gargs += @('--filter', "extension not in ('mp4', 'mov', 'm4v', 'webm')") }
        3 { $gargs += @('--filter', "extension in ('mp4', 'mov', 'm4v', 'webm')") }
    }

    if ($script:Settings.Limit -gt 0) { $gargs += @('--post-range', ("1-{0}" -f $script:Settings.Limit)) }
    if ($script:Settings.Meta) { $gargs += '--write-metadata' }
    if ($script:Settings.Proxy) { $gargs += @('--proxy', [string]$script:Settings.Proxy) }

    switch ($script:Settings.Login) {
        1 { $gargs += @('--cookies-from-browser', 'firefox') }
        2 { $gargs += @('--cookies-from-browser', 'chrome') }
        3 { $gargs += @('--cookies-from-browser', 'edge') }
        4 { $gargs += @('--cookies', (Get-CookiePath)) }
    }

    $targets = @($Target)
    $profileUser = Get-ProfileUsername $Target
    if ($profileUser -and $script:Settings.Type -ne 2) {
        $targets += ("https://www.instagram.com/{0}/reels/" -f $profileUser)
    }

    if ($DryRun) {
        Write-Host ''
        Write-Host '  [试运行] 下面是将要执行的参数：' -ForegroundColor Cyan
        foreach ($t in $targets) {
            $i = 0
            Write-Host ("    --- 目标：{0} ---" -f $t)
            $runArgs = @($gargs) + $t
            foreach ($a in $runArgs) {
                Write-Host ("    [{0}] {1}" -f $i, $a)
                $i++
            }
        }
        return 0
    }

    Write-Host ''
    Write-Host '  ------------------------------------------------------------'
    Write-Host ("  目标地址：{0}" -f $Target)
    if ($targets.Count -gt 1) { Write-Host ("  同时抓取：{0}" -f $targets[1]) }
    Write-Host ("  保存位置：{0}\instagram\" -f $dir)
    Write-Host ("  下载内容：{0}" -f (Get-TypeName $script:Settings.Type))
    Write-Host ("  登录方式：{0}" -f (Get-LoginName $script:Settings.Login))
    if ($script:Settings.Proxy) { Write-Host ("  使用代理：{0}" -f $script:Settings.Proxy) }
    if ($script:Settings.Limit -gt 0) { Write-Host ("  数量限制：最近 {0} 条" -f $script:Settings.Limit) }
    Write-Host '  ------------------------------------------------------------'
    Write-Host ''
    Write-Host '  开始下载，请保持窗口打开；中断后重新运行会自动跳过已下载内容。' -ForegroundColor Cyan
    Write-Host ''

    $writer = New-Object System.IO.StreamWriter($logFile, $false, [Text.Encoding]::UTF8)
    $code = 0
    $oldPath = $env:PATH
    $env:PATH = $script:Root + ';' + $oldPath
    try {
        foreach ($t in $targets) {
            $writer.WriteLine(("=== {0} ===" -f $t))
            if ($targets.Count -gt 1) {
                Write-Host ''
                Write-Host ("  >>> 正在处理：{0}" -f $t) -ForegroundColor Cyan
                Write-Host ''
            }
            $runArgs = @($gargs) + $t
            & $script:Exe @runArgs 2>&1 | ForEach-Object {
                $line = [string]$_
                Write-Host $line
                $writer.WriteLine($line)
            }
            $rc = $LASTEXITCODE
            if ($rc -ne 0 -and $code -eq 0) { $code = $rc }
        }
    } finally {
        $env:PATH = $oldPath
        $writer.Dispose()
    }

    Write-Host ''
    if ($code -eq 0) {
        Write-Host '  [完成] 下载结束。' -ForegroundColor Green
    } else {
        Write-Host ("  [提示] 本次运行没有正常结束，返回码 {0}。" -f $code) -ForegroundColor Yellow
        Write-Host '  常见原因：'
        Write-Host '    401 / 403  登录状态失效，请改用 Firefox 登录或 cookies.txt'
        Write-Host '    429        请求过于频繁，请等待一段时间再试'
        Write-Host '    连接超时   检查代理 / VPN 是否开启且可用'
        Write-Host '    UnboundLocalError  多为网络不通，检查代理后重试'
        if (Test-Path -LiteralPath $logFile) {
            $tail = Get-Content -LiteralPath $logFile -Tail 60 -Encoding UTF8 -ErrorAction SilentlyContinue | Out-String
            if ($tail -match '429') { Write-Host '  日志中检测到 429 限流。' -ForegroundColor Yellow }
            if ($tail -match '401|403|login required') { Write-Host '  日志中检测到登录失效。' -ForegroundColor Yellow }
            if ($tail -match 'NotFoundError') { Write-Host '  日志显示用户不存在或未登录，请先登录 Instagram 再试。' -ForegroundColor Yellow }
            if ($tail -match 'ConnectTimeout|timed out|UnboundLocalError') { Write-Host '  日志中检测到连接超时。' -ForegroundColor Yellow }
        }
        Write-Host ("  详细日志：{0}" -f $logFile)
    }

    Write-Host ("  文件位置：{0}\instagram\" -f $dir)
    if (Test-Path -LiteralPath $instagramDir) {
        $count = 0
        $count = (Get-ChildItem -LiteralPath $instagramDir -Recurse -File -ErrorAction SilentlyContinue |
                  Where-Object { $_.Extension.ToLowerInvariant() -in @('.jpg', '.jpeg', '.png', '.webp', '.gif', '.avif', '.heic', '.bmp', '.mp4', '.mov', '.m4v', '.webm') } |
                  Measure-Object).Count
        Write-Host ("  当前共有 {0} 个媒体文件。" -f $count)
    }
    Write-Host '  同一博主再次运行会自动跳过已下载内容，只补新帖。'

    if ($script:Interactive) {
        $open = Read-Host '  是否打开保存文件夹？[y/N]'
        if ($open -match '^[yY]') { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $dir) }
    }
    return $code
}

function Invoke-SettingsWizard {
    Show-Header
    Write-Host ''
    Write-Host '  【设置】每一项直接回车即可保持当前值' -ForegroundColor Yellow
    Write-Host ''
    Write-Host '  [1] 保存目录'
    Write-Host ("      当前：{0}" -f $script:Settings.SaveDir)
    $in = Read-Host '      相对路径或绝对路径，回车保持不变'
    if (-not [string]::IsNullOrWhiteSpace($in)) {
        $script:Settings.SaveDir = $in.Trim().Trim([char]'"')
    }

    Write-Host ''
    Write-Host '  [2] 代理设置'
    Write-Host '      Clash / V2Ray 常见地址：http://127.0.0.1:7890'
    Write-Host ("      当前：{0}" -f $script:Settings.Proxy)
    $in = Read-Host '      输入代理地址；输入 none 清除；回车保持不变'
    if (-not [string]::IsNullOrWhiteSpace($in)) {
        if ($in.Trim() -ieq 'none') { $script:Settings.Proxy = '' }
        else { $script:Settings.Proxy = $in.Trim() }
    }

    Write-Host ''
    Write-Host '  [3] 登录方式，多数内容需要登录后才能完整抓取'
    Write-Host '      [1] Firefox 登录状态   推荐'
    Write-Host '      [2] Chrome 登录状态    需完全退出 Chrome，新版可能解密失败'
    Write-Host '      [3] Edge 登录状态      同上'
    Write-Host '      [4] cookies.txt 文件   最稳妥'
    Write-Host '      [5] 不登录             仅公开内容，主页基本抓不到'
    Write-Host ("      当前：{0}" -f $script:Settings.Login)
    $in = Read-Host '      选择 1-5，回车保持不变'
    if ($in -match '^[1-5]$') { $script:Settings.Login = [int]$in }
    if ($script:Settings.Login -eq 4) {
        Write-Host ("      当前 cookies.txt：{0}" -f $script:Settings.CookieFile)
        $in = Read-Host '      cookies.txt 完整路径，回车保持不变'
        if (-not [string]::IsNullOrWhiteSpace($in)) {
            $script:Settings.CookieFile = $in.Trim().Trim([char]'"')
        }
    }

    Write-Host ''
    Write-Host '  [4] 下载内容'
    Write-Host '      [1] 全部：图片 + 视频 + Reels + 多图轮播'
    Write-Host '      [2] 仅图片'
    Write-Host '      [3] 仅视频'
    Write-Host ("      当前：{0}" -f $script:Settings.Type)
    $in = Read-Host '      选择 1-3，回车保持不变'
    if ($in -match '^[1-3]$') { $script:Settings.Type = [int]$in }

    Write-Host ''
    if ($script:Settings.Meta) { $metaNow = 'y' } else { $metaNow = 'n' }
    Write-Host '  [5] 保存帖子文案等元数据'
    Write-Host ("      当前：{0}" -f $metaNow)
    $in = Read-Host '      输入 y 保存，n 不保存，回车保持不变'
    if ($in -match '^[yY]') { $script:Settings.Meta = $true }
    elseif ($in -match '^[nN]') { $script:Settings.Meta = $false }

    Write-Host ''
    Write-Host '  [6] 只下载最近 N 条帖子'
    Write-Host ("      当前：{0}" -f $script:Settings.Limit)
    Write-Host '      输入 0 表示不限数量'
    $in = Read-Host '      输入数字，回车保持不变'
    if ($in -match '^\d+$') { $script:Settings.Limit = [int]$in }

    Write-Host ''
    if (Save-Settings) {
        Write-Host '  设置已保存。' -ForegroundColor Green
    }
    Write-Host ''
    Read-Host '  按回车返回主菜单'
}

Import-Settings
if ($PSBoundParameters.ContainsKey('SaveDir') -and -not [string]::IsNullOrWhiteSpace($SaveDir)) {
    $script:Settings.SaveDir = $SaveDir.Trim().Trim([char]'"')
}
if ($PSBoundParameters.ContainsKey('Proxy')) {
    $script:Settings.Proxy = $Proxy.Trim()
}
if ($PSBoundParameters.ContainsKey('Login') -and $Login -ge 1 -and $Login -le 5) {
    $script:Settings.Login = $Login
}
if ($PSBoundParameters.ContainsKey('CookieFile') -and -not [string]::IsNullOrWhiteSpace($CookieFile)) {
    $script:Settings.CookieFile = $CookieFile
}
if ($PSBoundParameters.ContainsKey('Type') -and $Type -ge 1 -and $Type -le 3) {
    $script:Settings.Type = $Type
}
if ($PSBoundParameters.ContainsKey('Limit') -and $Limit -ge 0) {
    $script:Settings.Limit = $Limit
}
if ($PSBoundParameters.ContainsKey('Meta') -and $Meta) {
    $script:Settings.Meta = $true
}

if (-not $script:Interactive) {
    if (-not (Ensure-Core)) { exit 5 }
    $target = Resolve-TargetUrl $Url
    if (-not $target) {
        Write-Host '  [错误] 链接或用户名无效。' -ForegroundColor Red
        exit 6
    }
    $code = Invoke-DownloadFlow -Target $target
    exit $code
}

if (-not (Test-Path -LiteralPath $script:SettingsPath)) {
    if (Test-InstagramCookies $script:DefaultCookie) {
        $script:Settings.Login = 4
        $script:Settings.CookieFile = 'ins_cookies.txt'
        Save-Settings | Out-Null
        Write-Host ''
        Write-Host '  已自动使用本目录的 ins_cookies.txt 登录。' -ForegroundColor Green
        Write-Host ('  下载保存到：{0}\instagram' -f (Get-SaveDirPath)) -ForegroundColor DarkGray
        Write-Host '  要修改设置，进入主菜单后按 s。' -ForegroundColor DarkGray
        Start-Sleep -Milliseconds 900
    } else {
        Invoke-SettingsWizard
    }
}

if (-not (Ensure-Core)) {
    Read-Host '  按回车退出'
    exit 5
}

while ($true) {
    Show-Header
    Write-Host ''
    Write-Host '  输入 s 修改设置，u 更新内核，q 退出。'
    Write-Host ''
    $in = Read-Host '  请输入博主主页链接或用户名'
    if ([string]::IsNullOrWhiteSpace($in)) {
        if ([Console]::IsInputRedirected -and [Console]::In.EndOfStream) { break }
        continue
    }
    $cmd = $in.Trim().ToLowerInvariant()
    if ($cmd -eq 'q') { break }
    if ($cmd -eq 's') { Invoke-SettingsWizard; continue }
    if ($cmd -eq 'u') {
        Update-Core | Out-Null
        Write-Host ''
        Read-Host '  按回车返回主菜单'
        continue
    }
    $target = Resolve-TargetUrl $in
    if (-not $target) {
        Write-Host ''
        Write-Host '  [错误] 链接或用户名无效，请重新输入。' -ForegroundColor Red
        Start-Sleep -Seconds 2
        continue
    }
    Invoke-DownloadFlow -Target $target | Out-Null
    Write-Host ''
    Read-Host '  按回车返回主菜单'
}

exit 0
