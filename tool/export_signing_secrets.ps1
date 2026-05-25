# UTF-8 with BOM for Windows PowerShell 5.1
<#
.SYNOPSIS
    Export GitHub Secrets from existing tukorder-release.jks.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tool/export_signing_secrets.ps1
    powershell -ExecutionPolicy Bypass -File tool/export_signing_secrets.ps1 -Password 'YourPassword'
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
    Write-Host "[X] Not found: $JksPath" -ForegroundColor Red
    Write-Host 'Run first: powershell -ExecutionPolicy Bypass -File tool/setup_release_signing.ps1' -ForegroundColor Yellow
    exit 1
}

function Find-Keytool {
    if ($env:JAVA_HOME -and (Test-Path "$env:JAVA_HOME\bin\keytool.exe")) {
        return "$env:JAVA_HOME\bin\keytool.exe"
    }
    $cmd = Get-Command keytool -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $asJdk = "${env:ProgramFiles}\Android\Android Studio\jbr\bin\keytool.exe"
    if (Test-Path $asJdk) { return $asJdk }
    return $null
}

$keytool = Find-Keytool
if (-not $keytool) {
    Write-Host '[X] keytool not found' -ForegroundColor Red
    exit 1
}

if ([string]::IsNullOrWhiteSpace($Password)) {
    $sec = Read-Host -AsSecureString 'Keystore password'
    $Password = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
        [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
}

Write-Host ''
Write-Host '== SHA-256 (optional: android/EXPECTED_RELEASE_SHA256.txt) ==' -ForegroundColor Cyan
& $keytool -list -v -keystore $JksPath -alias $Alias -storepass $Password |
    Select-String -Pattern 'SHA256:|SHA1:|Owner:|Valid'

$base64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($JksPath))
$out = Join-Path $root 'android\app\tukorder-release.jks.base64'
$utf8NoBom = New-Object System.Text.UTF8Encoding $false
[System.IO.File]::WriteAllText($out, $base64, $utf8NoBom)

Write-Host ''
Write-Host "[OK] Base64: android/app/tukorder-release.jks.base64" -ForegroundColor Green
Write-Host ''
Write-Host 'GitHub Secrets:' -ForegroundColor Yellow
Write-Host '  ANDROID_KEYSTORE_BASE64     <- copy .base64 file (all text, one line)'
Write-Host '  ANDROID_KEYSTORE_PASSWORD   <- keystore password'
Write-Host "  ANDROID_KEY_ALIAS           <- $Alias"
Write-Host '  ANDROID_KEY_PASSWORD        <- same as keystore password'
Write-Host ''
Write-Host 'Open file: notepad android\app\tukorder-release.jks.base64' -ForegroundColor Cyan
