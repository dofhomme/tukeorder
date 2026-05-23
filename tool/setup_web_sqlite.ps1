# 生成 Web 预览所需的 sqflite_sw.js / sqlite3.wasm（避免中文路径下 webdev 失败）
$ErrorActionPreference = 'Stop'
$tmp = 'C:\tmp\sqflite_setup'
$webDir = Join-Path (Resolve-Path (Join-Path $PSScriptRoot '..')).Path 'web'
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
if (-not (Test-Path (Join-Path $tmp 'pubspec.yaml'))) {
  @"
name: sqflite_setup_helper
publish_to: none
environment:
  sdk: ">=3.3.0 <4.0.0"
dev_dependencies:
  sqflite_common_ffi_web: ^0.4.5
"@ | Set-Content (Join-Path $tmp 'pubspec.yaml') -Encoding UTF8
}
$env:Path = "$env:LOCALAPPDATA\Pub\Cache\bin;D:\flutter\bin;" + $env:Path
Set-Location $tmp
dart pub get
dart run sqflite_common_ffi_web:setup --force --dir $webDir
Write-Host "OK -> $webDir\sqflite_sw.js , sqlite3.wasm" -ForegroundColor Green
