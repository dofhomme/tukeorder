# 与 GitHub Actions「静态检查」步骤完全一致；推送前必须先通过。
# 中文路径下本机 flutter analyze 易崩溃，自动用 subst 映射到 ASCII 盘符再分析。
param(
    [switch]$SkipSubst
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$analyzeArgs = @(
    'analyze', 'lib', 'test',
    '--no-fatal-infos',
    '--no-fatal-warnings'
)

function Invoke-Flutter {
    param([string[]]$Cmd)
    # Flutter 会把镜像提示写到 stderr，Stop 模式下会误判为失败
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & flutter @Cmd 2>&1 | ForEach-Object { Write-Host $_ }
        return $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prev
    }
}

function Invoke-FlutterAnalyze {
    param([string]$WorkDir)
    Push-Location $WorkDir
    try {
        Write-Host "flutter $($analyzeArgs -join ' ')" -ForegroundColor DarkGray
        return (Invoke-Flutter -Cmd $analyzeArgs)
    } finally {
        Pop-Location
    }
}

function Test-NeedsSubst {
    param([string]$Path)
    return $Path -match '[^\x00-\x7F]'
}

Write-Host '============================================' -ForegroundColor Cyan
Write-Host 'CI static check (flutter analyze)' -ForegroundColor Cyan
Write-Host '============================================' -ForegroundColor Cyan
Write-Host ''

$workDir = $root
$substDrive = $null

if (-not $SkipSubst -and (Test-NeedsSubst $root)) {
    Write-Host 'Non-ASCII project path detected; using subst for analyze...' -ForegroundColor Yellow
    $candidates = @('T:', 'X:', 'Y:', 'Z:')
    foreach ($d in $candidates) {
        $existing = (subst 2>$null | Select-String -Pattern "^$([regex]::Escape($d))" -SimpleMatch)
        if ($existing) { continue }
        subst $d $root 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) {
            $substDrive = $d
            $workDir = "${d}\"
            Write-Host "  mapped: $root -> $workDir" -ForegroundColor DarkGray
            break
        }
    }
    if (-not $substDrive) {
        Write-Host 'WARN: subst failed; analyzing in original path (may crash).' -ForegroundColor Yellow
    }
}

Push-Location $workDir
try {
    Write-Host 'flutter pub get' -ForegroundColor Yellow
    $pubCode = Invoke-Flutter -Cmd @('pub', 'get')
    if ($pubCode -ne 0) { exit $pubCode }
} finally {
    Pop-Location
}

$code = Invoke-FlutterAnalyze -WorkDir $workDir

if ($substDrive) {
    subst $substDrive /d 2>$null | Out-Null
}

Write-Host ''
if ($code -ne 0) {
    Write-Host 'Analyze FAILED. Fix errors above before push (same as GitHub CI).' -ForegroundColor Red
    exit $code
}

Write-Host 'Analyze OK (same rules as GitHub Actions).' -ForegroundColor Green
exit 0
