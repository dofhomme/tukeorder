# Push to GitHub and trigger cloud build (APK + Windows).
param(
    [string]$Message = 'chore: sync local changes to GitHub',
    [switch]$Release,
    [ValidateSet('major', 'minor', 'patch')]
    [string]$BumpLevel = 'patch',
    [string]$Notes = '',
    [switch]$SkipAnalyze
)

$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..')
Set-Location $root

$remote = 'https://github.com/dofhomme/tukeorder.git'
$actionsUrl = 'https://github.com/dofhomme/tukeorder/actions'
$bumpScript = Join-Path $PSScriptRoot 'bump_version.ps1'
$analyzeScript = Join-Path $PSScriptRoot 'ci_analyze.ps1'

Write-Host '============================================' -ForegroundColor Cyan
Write-Host 'Push to GitHub (trigger cloud build)' -ForegroundColor Cyan
Write-Host '============================================' -ForegroundColor Cyan
Write-Host ''

if ($Release) {
    Write-Host '[0/4] Bump version' -ForegroundColor Yellow
    # 必须用 hashtable 或显式命名参数；数组 splat 会把 "-Level" 当成 Level 的值
    if ($Notes) {
        & $bumpScript -Level $BumpLevel -Notes $Notes
    } else {
        & $bumpScript -Level $BumpLevel
    }
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $verLine = (Select-String -Path pubspec.yaml -Pattern '^version:\s*(.+)$').Matches[0].Groups[1].Value.Trim()
    if (-not $Message -or $Message -eq 'chore: sync local changes to GitHub') {
        $Message = "release: V$verLine"
    }
    Write-Host ''
}

$pub = (Select-String -Path pubspec.yaml -Pattern '^version:\s*(\d+\.\d+\.\d+)\+(\d+)$').Matches[0]
$pubVer = $pub.Groups[1].Value
$pubBuild = $pub.Groups[2].Value
$cfg = Get-Content server/app_version.json -Raw -Encoding UTF8 | ConvertFrom-Json
if ($cfg.version -ne $pubVer -or "$($cfg.build)" -ne $pubBuild) {
    Write-Host "Version mismatch: pubspec $pubVer+$pubBuild vs app_version.json $($cfg.version)+$($cfg.build)" -ForegroundColor Red
    exit 1
}

$hasOrigin = git remote get-url origin 2>$null
if (-not $hasOrigin) {
    git remote add origin $remote
}

if (-not $SkipAnalyze) {
    Write-Host '[pre] CI static check (flutter analyze)' -ForegroundColor Yellow
    & $analyzeScript
    if ($LASTEXITCODE -ne 0) {
        Write-Host 'Push aborted: fix analyze errors first (same as GitHub Actions).' -ForegroundColor Red
        exit $LASTEXITCODE
    }
    Write-Host ''
} else {
    Write-Host '[pre] Skip analyze (-SkipAnalyze)' -ForegroundColor Yellow
    Write-Host ''
}

Write-Host '[1/3] git add -A' -ForegroundColor Yellow
git add -A
$status = git status --short
if (-not $status) {
    Write-Host 'Nothing to commit.' -ForegroundColor Green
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
    Write-Host 'Push failed.' -ForegroundColor Red
    exit $LASTEXITCODE
}

Write-Host ''
Write-Host 'Done. Cloud build started.' -ForegroundColor Green
Write-Host "Version: V$pubVer (build $pubBuild)" -ForegroundColor Green
Write-Host $actionsUrl
Start-Process $actionsUrl
