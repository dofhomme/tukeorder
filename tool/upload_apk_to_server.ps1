<#
.SYNOPSIS
    将本地 release/tukorder.apk 与 server/app_version.json 上传到 API 服务器。

.EXAMPLE
    pwsh tool/upload_apk_to_server.ps1
    pwsh tool/upload_apk_to_server.ps1 -ApkPath release/tukorder.apk -SshHost myserver
#>

param(
    [string]$ApkPath = "",
    [string]$SshHost = "myserver",
    [string]$RemoteRoot = "/www/wwwroot/tukorder"
)

$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..')

if (-not $ApkPath) {
    $ApkPath = Join-Path $root 'release/tukorder.apk'
}
if (-not (Test-Path $ApkPath)) {
    Write-Host "未找到 APK: $ApkPath" -ForegroundColor Red
    Write-Host "请先从 GitHub Actions 下载 tukorder.apk 到 release/ 目录" -ForegroundColor Yellow
    exit 1
}

$versionFile = Join-Path $root 'server/app_version.json'
if (-not (Test-Path $versionFile)) {
    Write-Host "未找到 server/app_version.json" -ForegroundColor Red
    exit 1
}

Write-Host "上传 APK -> ssh $SshHost:$RemoteRoot/downloads/tukorder.apk" -ForegroundColor Cyan
ssh $SshHost "mkdir -p $RemoteRoot/downloads && chown -R www:www $RemoteRoot/downloads"
scp $ApkPath "${SshHost}:${RemoteRoot}/downloads/tukorder.apk"
scp $versionFile "${SshHost}:${RemoteRoot}/app_version.json"
ssh $SshHost "chown www:www $RemoteRoot/downloads/tukorder.apk $RemoteRoot/app_version.json && ls -lh $RemoteRoot/downloads/tukorder.apk"

Write-Host ""
Write-Host "验证版本接口：" -ForegroundColor Cyan
ssh $SshHost "curl -sf https://api.imageok.cn/api/v1/app/version; echo; curl -sfI https://api.imageok.cn/downloads/tukorder.apk | head -n 3"
Write-Host ""
Write-Host "上传完成。" -ForegroundColor Green
