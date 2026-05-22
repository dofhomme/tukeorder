# 修补 pub-cache 里过时插件的 Android Gradle 配置
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$patchFile = Join-Path $PSScriptRoot 'patches\bluetooth_print_v2-build.gradle'
$pubCache = if ($env:PUB_CACHE) { $env:PUB_CACHE } else { Join-Path $env:LOCALAPPDATA 'Pub\Cache' }

Get-ChildItem $pubCache -Recurse -Filter 'build.gradle' -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match 'bluetooth_print_v2-[^\\]+\\android\\build\.gradle$' } |
    ForEach-Object {
        Write-Host "Patching: $($_.FullName)"
        Copy-Item $patchFile $_.FullName -Force
    }

Write-Host 'Android plugin patch done.' -ForegroundColor Green
