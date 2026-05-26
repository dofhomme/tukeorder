<#
.SYNOPSIS
    一键升版本号 —— 同时更新 pubspec.yaml、lib/config/app_config.dart、CHANGELOG.md。

.PARAMETER Level
    要升的级别：major / minor / patch（默认 patch）
      - major: 1.0.0 → 2.0.0（含破坏性变更）
      - minor: 1.0.0 → 1.1.0（新增功能）
      - patch: 1.0.0 → 1.0.1（修复缺陷）

.PARAMETER Notes
    本次更新的说明文字（直接写进 CHANGELOG，可省略）

.EXAMPLE
    pwsh tool/bump_version.ps1 -Level patch -Notes "修复蓝牙重连失败的问题"
    pwsh tool/bump_version.ps1 -Level minor
#>

[CmdletBinding()]
param(
    [ValidateSet('major', 'minor', 'patch')]
    [string]$Level = 'patch',
    [string]$Notes = ''
)

$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..')
Set-Location $root

# ---------- 1. 读 pubspec.yaml ----------
# 关键：必须显式指定 -Encoding UTF8，否则 Windows PowerShell 5.x 默认按 ANSI(GBK)
# 读取 UTF-8 文件，会把中文字符破坏成乱码后再以 UTF-8 写回。
$pubspecPath = 'pubspec.yaml'
$pubspec = Get-Content $pubspecPath -Raw -Encoding UTF8
if ($pubspec -notmatch '(?m)^version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)') {
    Write-Host '❌ pubspec.yaml 中找不到 X.Y.Z+N 格式的 version' -ForegroundColor Red
    exit 1
}
$major = [int]$matches[1]
$minor = [int]$matches[2]
$patch = [int]$matches[3]
$build = [int]$matches[4]

$oldVersion = "$major.$minor.$patch"
$oldBuild = $build

# ---------- 2. 计算新版本 ----------
switch ($Level) {
    'major' { $major++; $minor = 0; $patch = 0 }
    'minor' { $minor++; $patch = 0 }
    'patch' { $patch++ }
}
$build++

$newVersion = "$major.$minor.$patch"
$newBuild = $build
$versionLine = "$newVersion+$newBuild"

Write-Host "版本变更： $oldVersion (build $oldBuild)  →  $newVersion (build $newBuild)" -ForegroundColor Cyan

# ---------- 3. 更新 pubspec.yaml ----------
$newPubspec = $pubspec -replace '(?m)^version:\s*\d+\.\d+\.\d+\+\d+', "version: $versionLine"
# 写入 UTF-8（无 BOM），避免 Set-Content 破坏中文
function Write-Utf8NoBom([string]$Path, [string]$Content) {
    $utf8 = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($Path, $Content, $utf8)
}

Write-Utf8NoBom -Path $pubspecPath -Content $newPubspec
Write-Host '  ✔ pubspec.yaml'

# ---------- 4. 更新 app_config.dart ----------
$configPath = 'lib/config/app_config.dart'
if (Test-Path $configPath) {
    $c = Get-Content $configPath -Raw -Encoding UTF8
    $c = $c -replace "static const String appVersion = '[^']*';", "static const String appVersion = '$newVersion';"
    $c = $c -replace 'static const int buildNumber = \d+;', "static const int buildNumber = $newBuild;"
    Write-Utf8NoBom -Path $configPath -Content $c
    Write-Host '  ✔ lib/config/app_config.dart'
}

# ---------- 6. 更新 server/app_version.json（云端版本检查） ----------
$appVersionPath = 'server/app_version.json'
$downloadUrl = 'https://api.imageok.cn/downloads/tukorder.apk'
$winUrl = 'https://api.imageok.cn/downloads/tukorder-setup.exe'
$noteText = if ($Notes) { $Notes } else { "版本 V$newVersion (build $newBuild) 更新" }
$noteEscaped = $noteText -replace '\\', '\\\\' -replace '"', '\"'
$appVersionJson = @"
{
  "version": "$newVersion",
  "build": $newBuild,
  "forceUpdate": false,
  "downloadUrl": "$downloadUrl",
  "notes": "$noteEscaped",
  "windowsVersion": "$newVersion",
  "windowsBuild": $newBuild,
  "windowsDownloadUrl": "$winUrl",
  "windowsReleaseNotes": "$noteEscaped"
}
"@
Write-Utf8NoBom -Path $appVersionPath -Content $appVersionJson
Write-Host '  ✔ server/app_version.json（含 Android + Windows 字段）'

# ---------- 5. 更新 CHANGELOG.md ----------
$changelogPath = 'CHANGELOG.md'
$today = Get-Date -Format 'yyyy-MM-dd'
$noteLine = if ($Notes) { "- $Notes" } else { '- _在此填写本次变更内容_' }

$entry = @"
## [$newVersion] - $today

### 变更（$Level）

$noteLine

"@

if (Test-Path $changelogPath) {
    $old = Get-Content $changelogPath -Raw -Encoding UTF8
    # 在第一个 "## [" 之前插入
    if ($old -match '(?ms)^(.*?)(\r?\n## \[)') {
        $head = $matches[1]
        $tail = $old.Substring($head.Length)
        $newContent = $head + "`n$entry" + $tail
        Write-Utf8NoBom -Path $changelogPath -Content $newContent
    } else {
        $merged = $old + "`n$entry"
        Write-Utf8NoBom -Path $changelogPath -Content $merged
    }
    Write-Host '  ✔ CHANGELOG.md'
}

Write-Host ''
Write-Host '============================================' -ForegroundColor Green
Write-Host "✔ 已升级到 V$newVersion" -ForegroundColor Green
Write-Host '============================================' -ForegroundColor Green
Write-Host ''
Write-Host '下一步：' -ForegroundColor Cyan
Write-Host '  · 校验改动：git diff'
Write-Host '  · 跑测试：  flutter analyze && flutter test'
Write-Host '  · 打包：    pwsh tool/build_apk.ps1'
Write-Host '  · 提交：    git commit -am "chore: release V'$newVersion'"'
Write-Host ''
