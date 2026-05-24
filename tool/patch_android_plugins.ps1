# 修补 pub-cache 里过时插件的 Android Gradle 配置
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$patchFile = Join-Path $PSScriptRoot 'patches\bluetooth_print_v2-build.gradle'
$pubCache = if ($env:PUB_CACHE) { $env:PUB_CACHE } else { Join-Path $env:LOCALAPPDATA 'Pub\Cache' }

Get-ChildItem $pubCache -Recurse -Filter 'build.gradle' -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match 'bluetooth_print_v2-[^\\]+\\android\\build\.gradle$' } |
    ForEach-Object {
        Write-Host "Patching gradle: $($_.FullName)"
        Copy-Item $patchFile $_.FullName -Force
    }

$py = Join-Path $PSScriptRoot 'patch_bluetooth_bonded.py'
$pyCn = Join-Path $PSScriptRoot 'patch_print_content_chinese.py'
if (Get-Command python -ErrorAction SilentlyContinue) {
    python $py $pubCache
    python $pyCn $pubCache
} elseif (Get-Command python3 -ErrorAction SilentlyContinue) {
    python3 $py $pubCache
    python3 $pyCn $pubCache
}

Write-Host 'Android plugin patch done.' -ForegroundColor Green
