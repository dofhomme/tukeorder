<#
.SYNOPSIS
    本地改完后一键推送到 GitHub，触发云端自动打包 APK / Windows。

.DESCRIPTION
    APK 只在 GitHub Actions 云端构建，不在本机打包。
    发版前务必先升版本号，否则线上检测不到更新（build 号必须递增）。

.PARAMETER Message
    Git 提交说明

.PARAMETER Release
    发版模式：先执行 bump_version.ps1 升版本号，再提交推送

.PARAMETER BumpLevel
    与 bump_version.ps1 一致：major / minor / patch（默认 patch）

.PARAMETER Notes
    写入 server/app_version.json 的更新说明（-Release 时建议填写）

.EXAMPLE
    powershell -File tool/push_and_build.ps1 -Release -Notes "修复开单数量"
    powershell -File tool/push_and_build.ps1 -Message "fix: 某问题"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$Message = 'chore: sync local changes to GitHub',
    [switch]$Release,
    [ValidateSet('major', 'minor', 'patch')]
    [string]$BumpLevel = 'patch',
    [string]$Notes = ''
)

$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..')
Set-Location $root

$remote = 'https://github.com/dofhomme/tukeorder.git'
$actionsUrl = 'https://github.com/dofhomme/tukeorder/actions'
$bumpScript = Join-Path $PSScriptRoot 'bump_version.ps1'

Write-Host '============================================' -ForegroundColor Cyan
Write-Host '图可开单打印 · 推送到 GitHub（触发云端打包）' -ForegroundColor Cyan
Write-Host '============================================' -ForegroundColor Cyan
Write-Host ''

if ($Release) {
    Write-Host '[0/4] 升版本号（pubspec / app_config / app_version.json）' -ForegroundColor Yellow
    $bumpArgs = @('-Level', $BumpLevel)
    if ($Notes) { $bumpArgs += @('-Notes', $Notes) }
    & $bumpScript @bumpArgs
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $verLine = (Select-String -Path pubspec.yaml -Pattern '^version:\s*(.+)$').Matches[0].Groups[1].Value.Trim()
    if (-not $Message -or $Message -eq 'chore: sync local changes to GitHub') {
        $Message = "release: V$verLine"
    }
    Write-Host ''
}

# 发版前校验三处版本一致
$pub = (Select-String -Path pubspec.yaml -Pattern '^version:\s*(\d+\.\d+\.\d+)\+(\d+)$').Matches[0]
$pubVer = $pub.Groups[1].Value
$pubBuild = $pub.Groups[2].Value
$cfg = Get-Content server/app_version.json -Raw -Encoding UTF8 | ConvertFrom-Json
if ($cfg.version -ne $pubVer -or "$($cfg.build)" -ne $pubBuild) {
    Write-Host "❌ 版本不一致：pubspec $pubVer+$pubBuild，app_version.json $($cfg.version)+$($cfg.build)" -ForegroundColor Red
    Write-Host '   请运行: powershell -File tool/bump_version.ps1 -Level patch -Notes "更新说明"' -ForegroundColor Yellow
    exit 1
}

$hasOrigin = git remote get-url origin 2>$null
if (-not $hasOrigin) {
    Write-Host '未配置 origin，正在添加远程仓库...' -ForegroundColor Yellow
    git remote add origin $remote
}

$stepAdd = if ($Release) { '[1/4]' } else { '[1/3]' }
$stepCommit = if ($Release) { '[2/4]' } else { '[2/3]' }
$stepPush = if ($Release) { '[3/4]' } else { '[3/3]' }

Write-Host "$stepAdd git add -A" -ForegroundColor Yellow
git add -A
$status = git status --short
if (-not $status) {
    Write-Host '没有需要提交的改动，无需推送。' -ForegroundColor Green
    exit 0
}
Write-Host $status

Write-Host ''
Write-Host "$stepCommit git commit -m `"$Message`"" -ForegroundColor Yellow
git commit -m $Message

Write-Host ''
Write-Host "$stepPush git push origin main" -ForegroundColor Yellow
$env:GCM_INTERACTIVE = 'always'
git push origin main
if ($LASTEXITCODE -ne 0) {
    Write-Host '推送失败，请检查 GitHub 登录。' -ForegroundColor Red
    exit $LASTEXITCODE
}

Write-Host ''
Write-Host '============================================' -ForegroundColor Green
Write-Host '✔ 已推送到 GitHub，云端正在自动打包' -ForegroundColor Green
Write-Host "  版本: V$pubVer (build $pubBuild)" -ForegroundColor Green
Write-Host '============================================' -ForegroundColor Green
Write-Host ''
Write-Host '约 5-10 分钟后：' -ForegroundColor Cyan
Write-Host "  $actionsUrl"
Write-Host '  → Artifacts: tukorder (APK) / tukorder-windows (.exe)'
Write-Host '  → 成功后 api.imageok.cn 版本接口会变为 build '$pubBuild
Write-Host ''
Start-Process $actionsUrl
