<#
.SYNOPSIS
    从已有 tukorder-release.jks 导出 GitHub Secrets 所需内容（不重新生成 keystore）。

.EXAMPLE
    pwsh tool/export_signing_secrets.ps1
    pwsh tool/export_signing_secrets.ps1 -Password '你的密码'
#>

[CmdletBinding()]
param(
    [string]$Password = '',
    [string]$Alias = 'tukorder',
    [string]$JksPath = 'android/app/tukorder-release.jks'
)

$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..')
Set-Location $root

if (-not (Test-Path $JksPath)) {
    Write-Host "❌ 未找到 $JksPath" -ForegroundColor Red
    Write-Host '请先运行: pwsh tool/setup_release_signing.ps1' -ForegroundColor Yellow
    exit 1
}

$keytool = $null
if ($env:JAVA_HOME -and (Test-Path "$env:JAVA_HOME\bin\keytool.exe")) {
    $keytool = "$env:JAVA_HOME\bin\keytool.exe"
}
elseif (Get-Command keytool -ErrorAction SilentlyContinue) {
    $keytool = 'keytool'
}
else {
    $jdk = "${env:ProgramFiles}\Android\Android Studio\jbr\bin\keytool.exe"
    if (Test-Path $jdk) { $keytool = $jdk }
}
if (-not $keytool) {
    Write-Host '❌ 找不到 keytool' -ForegroundColor Red
    exit 1
}

if ([string]::IsNullOrWhiteSpace($Password)) {
    $sec = Read-Host -AsSecureString 'Keystore 密码'
    $Password = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
        [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
}

Write-Host ''
Write-Host '== 证书指纹（请写入 android/EXPECTED_RELEASE_SHA256.txt）==' -ForegroundColor Cyan
& $keytool -list -v -keystore $JksPath -alias $Alias -storepass $Password |
    Select-String -Pattern 'SHA256:|SHA1:|Owner:|Valid'

$base64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($JksPath))
$out = 'android/app/tukorder-release.jks.base64'
[System.IO.File]::WriteAllText((Join-Path $root $out), $base64)
Write-Host ''
Write-Host "✓ Base64 已写入: $out" -ForegroundColor Green
Write-Host ''
Write-Host '在 GitHub → Settings → Secrets → Actions 配置：' -ForegroundColor Yellow
Write-Host '  ANDROID_KEYSTORE_BASE64     ← 复制上述 .base64 文件全部内容'
Write-Host '  ANDROID_KEYSTORE_PASSWORD   ← keystore 密码'
Write-Host "  ANDROID_KEY_ALIAS           ← $Alias"
Write-Host '  ANDROID_KEY_PASSWORD        ← 与 keystore 密码相同'
Write-Host ''
Write-Host '配置完成后重新 push，CI 将用同一份签名构建，用户可正常升级。' -ForegroundColor Green
