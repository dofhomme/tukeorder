<#
.SYNOPSIS
    一次性项目初始化：生成 android/windows 平台目录，并保留本仓库已有的自定义文件。

.DESCRIPTION
    脚本流程：
      1. 备份本仓库已有的 android/app/src/main/AndroidManifest.xml（含蓝牙权限）
      2. 执行 flutter create --platforms=android,windows .
      3. 恢复 AndroidManifest.xml
      4. 修正 android/app/build.gradle(.kts) 的 applicationId / minSdkVersion
      5. flutter pub get

.EXAMPLE
    pwsh tool/setup.ps1
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..')
Set-Location $root

Write-Host '============================================' -ForegroundColor Cyan
Write-Host '图可开单打印 · 项目初始化' -ForegroundColor Cyan
Write-Host '============================================' -ForegroundColor Cyan
Write-Host ''

# ---------- 1. 检查 Flutter ----------
Write-Host '[1/5] 检查 Flutter 环境...' -ForegroundColor Yellow
$flutter = Get-Command flutter -ErrorAction SilentlyContinue
if (-not $flutter) {
    Write-Host '  ❌ 找不到 flutter 命令，请先安装 Flutter SDK 并加入 PATH' -ForegroundColor Red
    Write-Host '     下载：https://docs.flutter.dev/get-started/install/windows' -ForegroundColor Red
    exit 1
}
flutter --version
Write-Host ''

# ---------- 2. 备份自定义文件 ----------
Write-Host '[2/5] 备份自定义文件...' -ForegroundColor Yellow
$manifestPath = 'android/app/src/main/AndroidManifest.xml'
$backupDir = '.setup-backup'
New-Item -ItemType Directory -Force -Path $backupDir | Out-Null

if (Test-Path $manifestPath) {
    Copy-Item $manifestPath (Join-Path $backupDir 'AndroidManifest.xml') -Force
    Write-Host "  ✔ 已备份 $manifestPath"
} else {
    Write-Host "  ⚠ 未找到 $manifestPath，跳过备份" -ForegroundColor Yellow
}

# ---------- 3. flutter create ----------
Write-Host ''
Write-Host '[3/5] 生成平台目录（flutter create）...' -ForegroundColor Yellow
flutter create --project-name kaidan_printer --org cn.tuke --platforms=android,windows,web .
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

# ---------- 4. 恢复 & 修补 ----------
Write-Host ''
Write-Host '[4/5] 恢复自定义文件并修补 Gradle 配置...' -ForegroundColor Yellow

$backupManifest = Join-Path $backupDir 'AndroidManifest.xml'
if (Test-Path $backupManifest) {
    Copy-Item $backupManifest $manifestPath -Force
    Write-Host "  ✔ 已恢复 AndroidManifest.xml"
}

# 修补 build.gradle / build.gradle.kts：把 minSdkVersion 抬到 21
$gradleFiles = @(
    'android/app/build.gradle',
    'android/app/build.gradle.kts'
)
foreach ($gf in $gradleFiles) {
    if (-not (Test-Path $gf)) { continue }
    $c = Get-Content $gf -Raw
    # minSdk = flutter.minSdkVersion  或  minSdkVersion flutter.minSdkVersion
    $c2 = $c -replace 'minSdk\s*=?\s*flutter\.minSdkVersion', 'minSdk = 21'
    $c2 = $c2 -replace 'minSdkVersion\s+flutter\.minSdkVersion', 'minSdkVersion 21'
    if ($c2 -ne $c) {
        Set-Content -Path $gf -Value $c2 -NoNewline
        Write-Host "  ✔ 已将 $gf 的 minSdk 提升到 21"
    }
}

# ---------- 5. flutter pub get ----------
Write-Host ''
Write-Host '[5/5] 拉取依赖（flutter pub get）...' -ForegroundColor Yellow
flutter pub get
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host ''
Write-Host '============================================' -ForegroundColor Green
Write-Host '✔ 初始化完成！' -ForegroundColor Green
Write-Host '============================================' -ForegroundColor Green
Write-Host ''
Write-Host '下一步：' -ForegroundColor Cyan
Write-Host '  · 电脑预览：  flutter run -d windows'
Write-Host '  · 手机调试：  flutter run -d [设备ID]'
Write-Host '  · 打 APK ：   pwsh tool/build_apk.ps1'
Write-Host '  · 升版本：    pwsh tool/bump_version.ps1 -Level patch'
Write-Host ''
