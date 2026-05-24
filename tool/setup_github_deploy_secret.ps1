<#
.SYNOPSIS
    生成 GitHub Secret DEPLOY_SSH_KEY（Base64 单行，避免多行粘贴损坏）。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tool/setup_github_deploy_secret.ps1
#>

$ErrorActionPreference = 'Stop'
$keyPath = Join-Path $PSScriptRoot 'github_deploy_key'
$pubPath = "$keyPath.pub"

if (-not (Test-Path $keyPath)) {
    ssh-keygen -t ed25519 -f $keyPath -N '""' -C 'github-actions-tukorder'
    Write-Host "已生成新密钥: $keyPath" -ForegroundColor Yellow
    Write-Host "请将下面公钥加入服务器 authorized_keys（若尚未添加）:" -ForegroundColor Yellow
    Get-Content $pubPath
    Write-Host ""
}

$b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($keyPath))
$b64 | Set-Clipboard

Write-Host '已复制 Base64 私钥到剪贴板（单行）。' -ForegroundColor Green
Write-Host ''
Write-Host 'GitHub Secrets -> DEPLOY_SSH_KEY:' -ForegroundColor Cyan
Write-Host '  删除旧内容，粘贴剪贴板整行 Base64，保存'
Write-Host ''
Write-Host '其他 Secret:' -ForegroundColor Cyan
Write-Host '  DEPLOY_SSH_HOST = 45.119.97.144'
Write-Host '  DEPLOY_SSH_USER = root'
Write-Host '  DEPLOY_SSH_PORT = 61257'
Write-Host ''
Write-Host '公钥指纹（服务器上应有 github-actions-tukorder）:' -ForegroundColor Cyan
ssh-keygen -lf $pubPath 2>$null
Write-Host ''
Write-Host '更新后到 Actions -> Re-run failed jobs' -ForegroundColor Yellow
