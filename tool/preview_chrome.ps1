<#
.SYNOPSIS
    启动 Chrome 本地预览（固定端口 7357）

.DESCRIPTION
    预览地址永久为: http://localhost:7357
    修改端口请同时改本脚本中的 $PreviewPort 常量。

.EXAMPLE
    pwsh tool/preview_chrome.ps1
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$PreviewPort = 7357
$PreviewUrl = "http://localhost:$PreviewPort"

$root = Resolve-Path (Join-Path $PSScriptRoot '..')
Set-Location $root

# Flutter + 中国镜像（与项目其他脚本一致）
$flutterBin = 'D:\flutter\bin'
if (Test-Path (Join-Path $flutterBin 'flutter.bat')) {
    $env:Path = "$flutterBin;" + $env:Path
}
$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'

$flutter = Get-Command flutter -ErrorAction SilentlyContinue
if (-not $flutter) {
    Write-Host '找不到 flutter 命令，请确认 Flutter SDK 已安装并在 PATH 中' -ForegroundColor Red
    exit 1
}

Write-Host '============================================' -ForegroundColor Cyan
Write-Host '图可开单打印 · Chrome 预览' -ForegroundColor Cyan
Write-Host "固定地址: $PreviewUrl" -ForegroundColor Green
Write-Host '============================================' -ForegroundColor Cyan
Write-Host ''
Write-Host '快捷键: r=热重载  R=热重启  q=退出' -ForegroundColor Yellow
Write-Host ''

flutter run -d chrome --web-port=$PreviewPort
