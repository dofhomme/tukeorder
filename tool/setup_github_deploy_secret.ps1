<#
.SYNOPSIS
    将 GitHub Actions 部署私钥复制到剪贴板，用于更新 DEPLOY_SSH_KEY Secret。

.EXAMPLE
    pwsh tool/setup_github_deploy_secret.ps1
#>

$ErrorActionPreference = 'Stop'
$keyPath = Join-Path $PSScriptRoot 'github_deploy_key'
if (-not (Test-Path $keyPath)) {
    Write-Host '未找到 tool/github_deploy_key，请先运行一次 CI 配置或联系管理员生成。' -ForegroundColor Red
    exit 1
}

Get-Content $keyPath -Raw | Set-Clipboard
Write-Host '已复制部署私钥到剪贴板。' -ForegroundColor Green
Write-Host ''
Write-Host '请到 GitHub 更新 Secret：' -ForegroundColor Cyan
Write-Host '  https://github.com/dofhomme/tukeorder/settings/secrets/actions'
Write-Host ''
Write-Host '  1. 编辑 DEPLOY_SSH_KEY -> 粘贴剪贴板全部内容 -> Update secret'
Write-Host '  2. 确认 DEPLOY_SSH_HOST = 45.119.97.144'
Write-Host '  3. 确认 DEPLOY_SSH_USER = root'
Write-Host '  4. 确认 DEPLOY_SSH_PORT = 61257'
Write-Host ''
Write-Host '然后到 Actions 重新运行失败的 workflow，或 push 触发新构建。' -ForegroundColor Yellow
