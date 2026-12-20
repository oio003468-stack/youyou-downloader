#requires -version 5.1
$ErrorActionPreference = 'Stop'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}
$UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36'
$exe = Join-Path (Split-Path -Parent $PSScriptRoot) '工具\N_m3u8DL-RE.exe'
$localRaw = (Get-Item -LiteralPath $exe).VersionInfo.ProductVersion
$local = ([regex]::Match($localRaw, '\d+\.\d+\.\d+')).Value
Write-Host ''
Write-Host '  N_m3u8DL-RE - 手动检查更新' -ForegroundColor Cyan
Write-Host ('  本目录版本：' + $local + '  (' + $localRaw + ')')

$latest = $null; $url = $null
try {
    $r = Invoke-RestMethod -Uri 'https://api.github.com/repos/nilaoda/N_m3u8DL-RE/releases/latest' -TimeoutSec 25 -Headers @{ 'User-Agent' = $UA } -UseBasicParsing
    $latest = ([regex]::Match([string]$r.tag_name, '\d+\.\d+\.\d+')).Value
    $asset = $r.assets | Where-Object { $_.name -like '*win-x64*' } | Select-Object -First 1
    if ($asset) { $url = $asset.browser_download_url }
} catch {
    Write-Host ('  查询失败：' + $_.Exception.Message) -ForegroundColor Yellow
    Write-Host '  可手动打开 https://github.com/nilaoda/N_m3u8DL-RE/releases'
}

if ($latest) {
    Write-Host ('  最新发行版：' + $latest)
    if ([version]$latest -gt [version]$local) {
        Write-Host '  有新版本可用。' -ForegroundColor Green
        if ($url) { Write-Host ('  下载：' + $url) -ForegroundColor Green }
        Write-Host '  更新：先关掉「备用入口\抓取服务.bat」窗口，用新的 N_m3u8DL-RE.exe 覆盖 工具 目录里的同名文件，再重新打开服务。' -ForegroundColor Yellow
    } else {
        Write-Host '  已是最新发行版，无需更新。' -ForegroundColor Green
    }
}
if ($env:MDM_NO_PAUSE -ne '1') { Read-Host '按回车关闭' }