# M3U8 Video Downloader - interactive loop, sequential naming 1..999
$ErrorActionPreference = 'Continue'
Set-Location -LiteralPath $PSScriptRoot

$exe = Join-Path $PSScriptRoot 'N_m3u8DL-RE.exe'
$ff  = Join-Path $PSScriptRoot 'ffmpeg.exe'
$out = Join-Path $PSScriptRoot 'output'
$tmp = Join-Path $PSScriptRoot 'tmp'
$log = Join-Path $PSScriptRoot 'log.txt'
$MAXNUM = 999
$VIDEO_EXT = @('.mp4', '.mkv', '.ts', '.flv')
$IMG_EXT = @('.jpg', '.jpeg', '.png', '.webp', '.gif', '.avif', '.heic', '.bmp')
$imgWorker = Join-Path $PSScriptRoot 'image_dl.ps1'
$insWorker = Join-Path $PSScriptRoot 'ins_dl.ps1'
$xWorker = Join-Path $PSScriptRoot 'x_dl.ps1'
$psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
if (-not (Test-Path -LiteralPath $psExe)) { $psExe = 'powershell.exe' }

# 墙外图片要走代理：自动探测常见本地端口
function Get-LocalProxy {
    foreach ($p in @(7897, 7890, 7891, 10808, 10809, 1080, 8888, 8080)) {
        $c = $null
        try {
            $c = New-Object System.Net.Sockets.TcpClient
            $iar = $c.BeginConnect('127.0.0.1', $p, $null, $null)
            if (-not $iar.AsyncWaitHandle.WaitOne(400)) { $c.Close(); continue }
            $c.EndConnect($iar)
            $c.Close()
            return ('http://127.0.0.1:' + $p)
        } catch { if ($c) { try { $c.Close() } catch { } } }
    }
    return ''
}

# 某个编号是否已被占用（output 里已存在同名视频）
function Test-NumberUsed([int]$n) {
    foreach ($ext in ($VIDEO_EXT + $IMG_EXT)) {
        if (Test-Path -LiteralPath (Join-Path $out ([string]$n + $ext))) { return $true }
    }
    return $false
}

# 从 from 开始找下一个空闲编号，找不到返回 0
function Find-FreeNumber([int]$from) {
    $n = $from
    while ($n -le $MAXNUM) {
        if (-not (Test-NumberUsed $n)) { return $n }
        $n++
    }
    return 0
}

if (-not (Test-Path -LiteralPath $exe)) {
    Write-Host ''
    Write-Host '[!] N_m3u8DL-RE.exe not found. Do not move files out of this folder.' -ForegroundColor Red
    Write-Host ''
    try { Read-Host 'Press Enter to close' | Out-Null } catch {}
    exit 1
}
if (-not (Test-Path -LiteralPath $ff)) {
    Write-Host ''
    Write-Host '[!] ffmpeg.exe not found. Merge to mp4 will fail.' -ForegroundColor Red
}
New-Item -ItemType Directory -Force -Path $out, $tmp | Out-Null

# 每次打开软件从 1 开始，自动跳过 output 里已有的编号
$nextNum = Find-FreeNumber 1
$count = 0
Add-Content -LiteralPath $log -Value ("[" + (Get-Date) + "] start, first number = " + $nextNum) -Encoding UTF8

while ($true) {
    Write-Host ''
    Write-Host '==================================================' -ForegroundColor Cyan
    Write-Host '              M3U8 视频下载器' -ForegroundColor Cyan
    Write-Host '==================================================' -ForegroundColor Cyan
    if ($count -gt 0) { Write-Host ("  本次已下载: $count 个") -ForegroundColor Green }
    if ($nextNum -gt 0) { Write-Host ("  下一个文件将命名为: " + $nextNum) -ForegroundColor DarkGray }
    Write-Host '  把 m3u8 链接粘贴到下面，按回车开始下载'
    Write-Host '  直接按回车，或输入 q，退出程序'
    Write-Host ''

    $url = ''
    try { $url = Read-Host '链接' } catch { break }
    $url = $url.Trim().Trim('"').Trim("'")

    if ([string]::IsNullOrWhiteSpace($url)) { break }
    if ($url -ieq 'q' -or $url -ieq 'quit') { break }

    # Instagram 链接交给博主下载模块（支持主页批量、单帖、Reels）
    if ($url -match '(?i)^https?://(?:[\w-]+\.)*instagram\.com/') {
        if (-not (Test-Path -LiteralPath $insWorker)) {
            Write-Host ''
            Write-Host '  [错误] 缺少 ins_dl.ps1，无法下载 Instagram 链接。' -ForegroundColor Red
            Write-Host '  请把整个 M3U8下载器 文件夹保持完整。' -ForegroundColor DarkGray
            continue
        }
        Write-Host ''
        Write-Host '  [INS] 检测到 Instagram 链接，转入博主下载模式...' -ForegroundColor Cyan
        Write-Host '  下载完成后文件在 output\instagram 里。' -ForegroundColor DarkGray
        Add-Content -LiteralPath $log -Value ("INS: " + $url) -Encoding UTF8
        & $psExe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $insWorker -Url $url
        $code = $LASTEXITCODE
        Add-Content -LiteralPath $log -Value ("INS exit=" + $code) -Encoding UTF8
        Write-Host ''
        if ($code -eq 0) {
            $count++
            Write-Host '  [完成] Instagram 内容已下载。' -ForegroundColor Green
        } else {
            Write-Host ("  [失败] Instagram 下载未完成，退出码 {0}。" -f $code) -ForegroundColor Red
            Write-Host '  常见原因：Cookie 过期、账号名写错、代理没开。' -ForegroundColor Yellow
            Write-Host '  也可以按启动菜单 7 单独打开 INS 下载器，按 s 修改登录方式。' -ForegroundColor DarkGray
        }
        Write-Host '  可以继续粘贴下一个链接了。'
        continue
    }

    # X / Twitter 主页或帖子交给 X 下载模块（gallery-dl，支持主页批量）
    if ($url -match '(?i)^https?://(?:www\.)?(?:x|twitter)\.com/(?:@)?([A-Za-z0-9_]{1,15})(?:/status/\d+)?(?:[/?#].*)?$') {
        $xUser = $matches[1].ToLower()
        $xReserved = @('home','explore','search','notifications','messages','settings','compose','login','logout','tos','privacy','about','download','jobs')
        $xIsStatus = ($url -match '(?i)/status/\d+')
        if (($xReserved -notcontains $xUser) -or $xIsStatus) {
            if (-not (Test-Path -LiteralPath $xWorker)) {
                Write-Host ''
                Write-Host '  [错误] 缺少 x_dl.ps1，无法下载 X 链接。' -ForegroundColor Red
                Write-Host '  请把整个 M3U8下载器 文件夹保持完整。' -ForegroundColor DarkGray
                continue
            }
            Write-Host ''
            Write-Host '  [X] 检测到 X / Twitter 链接，转入博主下载模式...' -ForegroundColor Cyan
            Write-Host '  下载完成后文件在 output\x\用户名 里。' -ForegroundColor DarkGray
            Add-Content -LiteralPath $log -Value ("X: " + $url) -Encoding UTF8
            & $psExe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $xWorker -Url $url
            $code = $LASTEXITCODE
            Add-Content -LiteralPath $log -Value ("X exit=" + $code) -Encoding UTF8
            Write-Host ''
            if ($code -eq 0) {
                $count++
                Write-Host '  [完成] X 内容已下载。' -ForegroundColor Green
            } else {
                Write-Host ("  [失败] X 下载未完成，退出码 {0}。" -f $code) -ForegroundColor Red
                Write-Host '  常见原因：代理没开、cookies.txt 里的 X 登录过期、该账号受限。' -ForegroundColor Yellow
            }
            Write-Host '  可以继续粘贴下一个链接了。'
            continue
        }
    }

    # 编号已用满 1-999
    if ($nextNum -eq 0) {
        $nextNum = Find-FreeNumber 1
        if ($nextNum -eq 0) {
            Write-Host ''
            Write-Host '--------------------------------------------------' -ForegroundColor Red
            Write-Host '  1 到 999 的编号已经全部用完了。' -ForegroundColor Red
            Write-Host '  请把 output 里的文件挪走或删掉一些，再重新打开本程序。' -ForegroundColor Red
            Write-Host '--------------------------------------------------' -ForegroundColor Red
            break
        }
    }

    # 可以先给个文件名（留空就用序号）；支持直接把网页标题粘进来，不用下完再改名
    $nameInput = ''
    try { $nameInput = (Read-Host '  文件名（直接回车 = 用序号）').Trim().Trim('"').Trim("'") } catch {}
    $saveName = [string]$nextNum
    if ($nameInput) {
        $nameInput = $nameInput -replace '[\\/:*?"<>|\r\n\t]', ' '
        $nameInput = $nameInput -replace '\s+', ' '
        $nameInput = $nameInput.Trim().Trim('.')
        if ($nameInput.Length -gt 100) { $nameInput = $nameInput.Substring(0, 100).Trim() }
        if ($nameInput) { $saveName = $nameInput }
    }

    Write-Host ''
    Write-Host ("[" + (Get-Date -Format 'HH:mm:ss') + "] 开始下载，请勿关闭窗口...") -ForegroundColor Yellow
    Write-Host ("  保存文件名: " + $saveName) -ForegroundColor DarkGray
    Add-Content -LiteralPath $log -Value ("LINK: " + $url + "  => " + $saveName) -Encoding UTF8

    # 图片地址走独立通道；视频照旧交给 N_m3u8DL-RE
    $isImg = ($url -match '\.(jpg|jpeg|png|webp|gif|avif|heic|bmp)(\?|#|$)') -or ($url -match 'pbs\.twimg\.com/media/')
    if ($isImg -and (Test-Path -LiteralPath $imgWorker)) {
        $reqDir = Join-Path $tmp ('img_' + (Get-Date -Format 'HHmmssfff'))
        New-Item -ItemType Directory -Force -Path $reqDir | Out-Null
        $reqFile = Join-Path $reqDir 'req.json'
        $payload = @{
            urls = @($url); saveName = $saveName; dir = $out
            referer = ''; ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
            cookie = ''; proxy = (Get-LocalProxy)
        }
        [System.IO.File]::WriteAllText($reqFile, ($payload | ConvertTo-Json -Depth 4), [System.Text.UTF8Encoding]::new($false))
        & $psExe -NoProfile -ExecutionPolicy Bypass -File $imgWorker $reqFile
        $code = $LASTEXITCODE
    } else {
        & $exe $url --auto-select --tmp-dir $tmp --save-dir $out --save-name $saveName --mux-after-done format=mp4 --ffmpeg-binary-path $ff --thread-count 64 --download-retry-count 8 --http-request-timeout 30 -mt
        $code = $LASTEXITCODE
    }
    Add-Content -LiteralPath $log -Value ("exit=" + $code) -Encoding UTF8

    Write-Host ''
    if ($code -eq 0) {
        $count++
        $made = Get-ChildItem -LiteralPath $out -File -ErrorAction SilentlyContinue |
                Where-Object { $_.BaseName -eq $saveName -and $_.Extension -in ($VIDEO_EXT + $IMG_EXT) } |
                Select-Object -First 1
        Write-Host '--------------------------------------------------'
        if ($made) {
            if ($isImg) {
                Write-Host ("  完成: " + $made.Name + "  (" + [math]::Round($made.Length / 1KB, 1) + " KB)") -ForegroundColor Green
            } else {
                Write-Host ("  完成: " + $made.Name + "  (" + [math]::Round($made.Length / 1MB, 1) + " MB)") -ForegroundColor Green
            }
        } else {
            Write-Host '  完成，文件已保存到 output 文件夹。' -ForegroundColor Green
        }
        Write-Host '--------------------------------------------------'
        # 成功后前进到下一个空闲编号
        $nextNum = Find-FreeNumber ($nextNum + 1)
    } else {
        Write-Host '--------------------------------------------------'
        Write-Host ("  这个链接下载失败，退出码 $code") -ForegroundColor Red
        Write-Host ('  编号 ' + $saveName + ' 仍然保留，可以重新粘贴这个链接再试。')
        Write-Host '  请检查上面的报错信息，或把 log.txt 发给我。'
        Write-Host '--------------------------------------------------'
    }
    Write-Host '  可以继续粘贴下一个链接了。'
}

Write-Host ''
Write-Host '==================================================' -ForegroundColor Cyan
Write-Host ("  已退出。本次共下载 $count 个")
Write-Host '  文件都在 output 文件夹里。'
Write-Host '==================================================' -ForegroundColor Cyan
Write-Host ''
try { Read-Host '按回车关闭窗口' | Out-Null } catch {}
