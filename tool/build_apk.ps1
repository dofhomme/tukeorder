<#
.SYNOPSIS
    【备用】本机打包 Android APK。正式发布请用 GitHub 云端：pwsh tool/push_and_build.ps1

.PARAMETER Mode
    构建模式：release（默认） / profile / debug

.PARAMETER SplitAbi
    是否按 ABI 拆分（armeabi-v7a / arm64-v8a / x86_64），减小单个 APK 体积。默认 false。

.EXAMPLE
    pwsh tool/build_apk.ps1
    pwsh tool/build_apk.ps1 -Mode release -SplitAbi
#>

[CmdletBinding()]
param(
    [ValidateSet('release', 'profile', 'debug')]
    [string]$Mode = 'release',
    [switch]$SplitAbi
)

$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..')
Set-Location $root

Write-Host '============================================' -ForegroundColor Cyan
Write-Host "图可开单打印 · 打包 APK ($Mode)" -ForegroundColor Cyan
Write-Host '============================================' -ForegroundColor Cyan

# ---------- 读取版本号 ----------
$pubspec = Get-Content 'pubspec.yaml' -Raw
if ($pubspec -notmatch '(?m)^version:\s*(\S+)') {
    Write-Host '❌ 无法从 pubspec.yaml 解析 version' -ForegroundColor Red
    exit 1
}
$version = $matches[1]
Write-Host "版本号：$version"

# ---------- 修补过时插件 Gradle ----------
& (Join-Path $PSScriptRoot 'patch_android_plugins.ps1')

# ---------- 构建 ----------
$args = @('build', 'apk', "--$Mode")
if ($SplitAbi) { $args += '--split-per-abi' }

Write-Host ''
Write-Host "执行：flutter $($args -join ' ')" -ForegroundColor Yellow
flutter @args
if ($LASTEXITCODE -ne 0) {
    Write-Host '❌ 构建失败' -ForegroundColor Red
    exit $LASTEXITCODE
}

# ---------- 复制到 release/ ----------
$outDir = 'release'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$apkSrcDir = 'build/app/outputs/flutter-apk'
$ts = Get-Date -Format 'yyyyMMdd-HHmm'

$copied = @()
$srcs = Get-ChildItem $apkSrcDir -Filter '*.apk' | Where-Object {
    $_.Name -notlike '*.sha1'
}

foreach ($src in $srcs) {
    # 命名：图可开单打印_v1.0.0_arm64-v8a_release.apk
    $abi = ''
    if ($src.Name -match 'app-(.+?)-release\.apk$') { $abi = "_$($matches[1])" }
    elseif ($src.Name -match 'app-release\.apk$')   { $abi = '' }
    elseif ($src.Name -match 'app-(.+?)\.apk$')     { $abi = "_$($matches[1])" }

    # 默认单包输出固定文件名 tukorder.apk；按 ABI 拆分时带后缀
    $baseName = if ($SplitAbi) { "tukorder$abi.apk" } else { 'tukorder.apk' }
    $dst = Join-Path $outDir $baseName
    Copy-Item $src.FullName $dst -Force
    $copied += $dst
    Write-Host "  ✔ $dst"
}

if ($copied.Count -eq 0) {
    Write-Host '⚠ 未找到产物 APK' -ForegroundColor Yellow
    exit 1
}

Write-Host ''
Write-Host '============================================' -ForegroundColor Green
Write-Host '✔ 打包完成' -ForegroundColor Green
Write-Host '============================================' -ForegroundColor Green
Write-Host "输出目录：$(Resolve-Path $outDir)" -ForegroundColor Cyan
Write-Host ''

# 自动打开输出目录
Start-Process explorer.exe (Resolve-Path $outDir).Path
