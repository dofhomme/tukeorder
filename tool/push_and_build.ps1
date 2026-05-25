<#
.SYNOPSIS
    本地改完后一键推送到 GitHub，触发云端自动打包 APK。

.DESCRIPTION
    APK 只在 GitHub Actions 云端构建，不在本机打包。
    推送后约 5-8 分钟到 Actions 下载 Artifacts「tukorder」。

.PARAMETER Message
    Git 提交说明

.EXAMPLE
    pwsh tool/push_and_build.ps1 -Message "fix: 修复开单数量"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$Message = 'chore: sync local changes to GitHub'
)

$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..')
Set-Location $root

$remote = 'https://github.com/dofhomme/tukeorder.git'
$actionsUrl = 'https://github.com/dofhomme/tukeorder/actions'

Write-Host '============================================' -ForegroundColor Cyan
Write-Host '图可开单打印 · 推送到 GitHub（触发云端打包）' -ForegroundColor Cyan
Write-Host '============================================' -ForegroundColor Cyan
Write-Host ''

# 确认已关联远程
$hasOrigin = git remote get-url origin 2>$null
if (-not $hasOrigin) {
    Write-Host '未配置 origin，正在添加远程仓库...' -ForegroundColor Yellow
    git remote add origin $remote
}

if (-not (Test-Path 'android/app/tukorder-release.jks')) {
    Write-Host '提示: 未检测到 android/app/tukorder-release.jks' -ForegroundColor Yellow
    Write-Host '  云端 APK 需在 GitHub 配置 ANDROID_KEYSTORE_* 四个 Secret，否则 CI 会失败。' -ForegroundColor Yellow
    Write-Host '  本地生成: pwsh tool/setup_release_signing.ps1' -ForegroundColor Yellow
    Write-Host '  导出 Secret: pwsh tool/export_signing_secrets.ps1' -ForegroundColor Yellow
    Write-Host ''
}

Write-Host '[1/3] git add -A' -ForegroundColor Yellow
git add -A
$status = git status --short
if (-not $status) {
    Write-Host '没有需要提交的改动，无需推送。' -ForegroundColor Green
    exit 0
}
Write-Host $status

Write-Host ''
Write-Host "[2/3] git commit -m `"$Message`"" -ForegroundColor Yellow
git commit -m $Message

Write-Host ''
Write-Host '[3/3] git push origin main' -ForegroundColor Yellow
$env:GCM_INTERACTIVE = 'always'
git push origin main
if ($LASTEXITCODE -ne 0) {
    Write-Host '推送失败，请检查 GitHub 登录。' -ForegroundColor Red
    exit $LASTEXITCODE
}

Write-Host ''
Write-Host '============================================' -ForegroundColor Green
Write-Host '✔ 已推送到 GitHub，云端正在自动打包 APK' -ForegroundColor Green
Write-Host '============================================' -ForegroundColor Green
Write-Host ''
Write-Host '约 5-8 分钟后下载：' -ForegroundColor Cyan
Write-Host "  $actionsUrl"
Write-Host '  → 最新绿色任务 → Artifacts → tukorder → tukorder.apk'
Write-Host ''
Start-Process $actionsUrl
