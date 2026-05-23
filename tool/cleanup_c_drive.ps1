# Safe C: cleanup - temp, caches, recycle bin, large backup/installer files
$ErrorActionPreference = 'SilentlyContinue'
$before = (Get-PSDrive C).Free
$freed = 0

function Remove-DirContent([string]$path, [string]$label) {
    if (-not (Test-Path $path)) { return }
    $size = (Get-ChildItem $path -Recurse -File -Force -EA SilentlyContinue | Measure-Object Length -Sum).Sum
    Get-ChildItem $path -Force -EA SilentlyContinue | Remove-Item -Recurse -Force -EA SilentlyContinue
    if ($size) {
        $script:freed += $size
        Write-Host ("  OK {0:N0} MB  {1}" -f ($size/1MB), $label)
    }
}

Write-Host "=== 1. Temp folders ===" -ForegroundColor Cyan
Remove-DirContent $env:TEMP "User TEMP"
Remove-DirContent "$env:LOCALAPPDATA\Temp" "LocalAppData Temp"
Remove-DirContent "C:\Windows\Temp" "Windows Temp"

Write-Host "=== 2. Browser / dev caches ===" -ForegroundColor Cyan
$chrome = "$env:LOCALAPPDATA\Google\Chrome\User Data"
@('Default\Cache', 'Default\Code Cache', 'Default\GPUCache', 'ShaderCache') | ForEach-Object {
    Remove-DirContent (Join-Path $chrome $_) "Chrome $_"
}
Remove-DirContent "$env:LOCALAPPDATA\npm-cache" "npm-cache"
Remove-DirContent "$env:LOCALAPPDATA\Pub\Cache" "Pub Cache"
Remove-DirContent "$env:USERPROFILE\.gradle\caches" "Gradle caches"
Remove-DirContent "$env:USERPROFILE\.android\build-cache" "Android build-cache"

Write-Host "=== 3. Editor logs/cache (keep projects) ===" -ForegroundColor Cyan
@(
    "$env:USERPROFILE\.cursor\logs",
    "$env:USERPROFILE\.cursor\CachedData",
    "$env:USERPROFILE\.cursor\Cache",
    "$env:USERPROFILE\.vscode\logs",
    "$env:USERPROFILE\.vscode\CachedData"
) | ForEach-Object { Remove-DirContent $_ $_ }

Write-Host "=== 4. Recycle bin ===" -ForegroundColor Cyan
Clear-RecycleBin -Force -EA SilentlyContinue
Write-Host "  OK Recycle Bin"

Write-Host "=== 5. Large installers/backups in Downloads & Temp (>80MB) ===" -ForegroundColor Cyan
$roots = @("$env:USERPROFILE\Downloads", $env:TEMP, "$env:LOCALAPPDATA\Temp")
foreach ($root in $roots) {
    if (-not (Test-Path $root)) { continue }
    Get-ChildItem $root -File -Force -EA SilentlyContinue | Where-Object {
        $_.Length -ge 80MB -and (
            $_.Extension -in '.zip','.iso','.msi','.exe','.bak','.old','.tmp' -or
            $_.Name -match 'flutter|sdk|backup|node-v'
        )
    } | ForEach-Object {
        if ($true) {
            $script:freed += $_.Length
            Remove-Item $_.FullName -Force
            Write-Host ("  DEL {0:N0} MB  {1}" -f ($_.Length/1MB), $_.FullName)
        }
    }
}

Write-Host "=== 6. App caches ===" -ForegroundColor Cyan
Remove-DirContent "$env:LOCALAPPDATA\JianyingPro\User Data\Cache" "JianyingPro Cache"
Remove-DirContent "$env:LOCALAPPDATA\sogoupdf\cache" "sogoupdf cache"

$after = (Get-PSDrive C).Free
Write-Host ""
Write-Host ("Freed about {0:N2} GB" -f ($freed/1GB)) -ForegroundColor Green
Write-Host ("Free space: {0:N2} GB -> {1:N2} GB" -f ($before/1GB), ($after/1GB)) -ForegroundColor Green
