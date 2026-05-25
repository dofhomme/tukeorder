# UTF-8 with BOM for Windows PowerShell 5.1
<#
.SYNOPSIS
    Setup Android release signing keystore (one-time).

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tool/setup_release_signing.ps1
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..')
Set-Location $root

function Write-Section($title) {
    Write-Host ''
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host "  $title" -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor Cyan
}

function Find-Keytool {
    if ($env:JAVA_HOME -and (Test-Path "$env:JAVA_HOME\bin\keytool.exe")) {
        return "$env:JAVA_HOME\bin\keytool.exe"
    }
    $cmd = Get-Command keytool -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $asJdk = "${env:ProgramFiles}\Android\Android Studio\jbr\bin\keytool.exe"
    if (Test-Path $asJdk) { return $asJdk }
  $asJdk86 = "${env:ProgramFiles(x86)}\Android\Android Studio\jbr\bin\keytool.exe"
    if (Test-Path $asJdk86) { return $asJdk86 }
    return $null
}

Write-Section '0/5 Check keytool'
$keytool = Find-Keytool
if (-not $keytool) {
    Write-Host '[X] keytool not found. Install JDK 17 or Android Studio.' -ForegroundColor Red
    Write-Host '    winget install Microsoft.OpenJDK.17' -ForegroundColor Yellow
    exit 1
}
Write-Host "[OK] keytool: $keytool" -ForegroundColor Green

Write-Section '1/5 Keystore options'
$jksPath = 'android/app/tukorder-release.jks'
$relStorePath = 'app/tukorder-release.jks'
$alias = 'tukorder'
$skipGen = $false

if (Test-Path $jksPath) {
    Write-Host "[!] $jksPath already exists." -ForegroundColor Yellow
    $reuse = Read-Host 'Reuse existing keystore? [Y/n]'
    if ($reuse -eq '' -or $reuse -match '^[Yy]') {
        Write-Host '[OK] Reuse existing keystore.' -ForegroundColor Green
        $skipGen = $true
    }
    else {
        Write-Host '[!] Will overwrite. Backup old file first!' -ForegroundColor Red
        $confirm = Read-Host 'Type OVERWRITE to confirm'
        if ($confirm -ne 'OVERWRITE') { Write-Host 'Cancelled.'; exit 0 }
        Remove-Item $jksPath -Force
        $skipGen = $false
    }
}

if (-not $skipGen) {
    Write-Host ''
    Write-Host 'Set keystore password (min 8 chars, keep it safe):' -ForegroundColor Yellow
    $pwd1 = Read-Host -AsSecureString 'Password'
    $pwd2 = Read-Host -AsSecureString 'Confirm password'
    $p1 = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
        [Runtime.InteropServices.Marshal]::SecureStringToBSTR($pwd1))
    $p2 = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
        [Runtime.InteropServices.Marshal]::SecureStringToBSTR($pwd2))
    if ($p1 -ne $p2) { Write-Host '[X] Passwords do not match' -ForegroundColor Red; exit 1 }
    if ($p1.Length -lt 8) { Write-Host '[X] Password must be at least 8 characters' -ForegroundColor Red; exit 1 }
    $password = $p1

    Write-Section '2/5 Generate keystore'
    Write-Host "Output: $jksPath" -ForegroundColor Yellow
    $dn = 'CN=TukOrder, OU=Mobile, O=Hangzhou Guangyu, L=Hangzhou, S=Zhejiang, C=CN'
    & $keytool -genkeypair -v `
        -keystore $jksPath `
        -alias $alias `
        -keyalg RSA -keysize 2048 -validity 36500 `
        -storepass $password -keypass $password `
        -dname $dn
    if ($LASTEXITCODE -ne 0) { Write-Host '[X] keytool failed' -ForegroundColor Red; exit 1 }
    Write-Host '[OK] keystore created' -ForegroundColor Green
}
else {
    Write-Section '2/5 Skip keystore generation'
    $sec = Read-Host -AsSecureString 'Enter existing keystore password'
    $password = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
        [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
}

Write-Section '3/5 Write android/key.properties'
$keyPropsPath = 'android/key.properties'
$keyProps = @"
# Do not commit. Must match GitHub Secrets ANDROID_KEYSTORE_*.
storeFile=$relStorePath
storePassword=$password
keyAlias=$alias
keyPassword=$password
"@
$keyPropsFull = Join-Path (Get-Location) ($keyPropsPath -replace '/', '\')
$utf8NoBom = New-Object System.Text.UTF8Encoding $false
[System.IO.File]::WriteAllText($keyPropsFull, $keyProps, $utf8NoBom)
Write-Host "[OK] $keyPropsPath" -ForegroundColor Green

Write-Section '4/5 SHA-256 fingerprint and Base64'
Write-Host 'SHA-256 (save for android/EXPECTED_RELEASE_SHA256.txt):' -ForegroundColor Yellow
& $keytool -list -v -keystore $jksPath -alias $alias -storepass $password |
    Select-String -Pattern 'SHA1:|SHA256:|Valid|Owner|Issuer'

$base64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($jksPath))
$base64Path = Join-Path (Get-Location) 'android\app\tukorder-release.jks.base64'
[System.IO.File]::WriteAllText($base64Path, $base64, $utf8NoBom)
Write-Host "[OK] Base64 written: android/app/tukorder-release.jks.base64" -ForegroundColor Green
Write-Host '     Delete this file after copying to GitHub Secrets.' -ForegroundColor Yellow

Write-Section '5/5 GitHub Secrets (Settings -> Secrets -> Actions)'
Write-Host 'https://github.com/dofhomme/tukeorder/settings/secrets/actions' -ForegroundColor Yellow
Write-Host ''
Write-Host '  ANDROID_KEYSTORE_BASE64' -ForegroundColor Cyan
Write-Host '    = full content of android/app/tukorder-release.jks.base64'
Write-Host ''
Write-Host '  ANDROID_KEYSTORE_PASSWORD' -ForegroundColor Cyan
Write-Host '    = your keystore password'
Write-Host ''
Write-Host '  ANDROID_KEY_ALIAS' -ForegroundColor Cyan
Write-Host "    = $alias"
Write-Host ''
Write-Host '  ANDROID_KEY_PASSWORD' -ForegroundColor Cyan
Write-Host '    = same as keystore password'
Write-Host ''
Write-Host '[!] Backup android/app/tukorder-release.jks + password offline!' -ForegroundColor Red
Write-Host '[OK] Done. Run: pwsh tool/export_signing_secrets.ps1 to re-export later.' -ForegroundColor Green
