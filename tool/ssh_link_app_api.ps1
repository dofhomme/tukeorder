<#
.SYNOPSIS
    通过 Cursor SSH 别名 myserver：部署 API + 修复 App/API/数据库联动

.EXAMPLE
    pwsh tool/ssh_link_app_api.ps1
#>
param([string]$SshHost = 'myserver')

$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..')
$remote = '/www/wwwroot/tukorder'

Write-Host "SSH -> $SshHost ($remote)" -ForegroundColor Cyan

& "$root\tool\deploy_to_server.ps1" -SshHost $SshHost

scp "$root\tool\remote_fix_integration.sh" "${SshHost}:${remote}/tool/remote_fix_integration.sh"
scp "$root\tool\fix_api_port_1314.sh" "${SshHost}:${remote}/tool/fix_api_port_1314.sh"

ssh $SshHost "sed -i 's/\r$//' $remote/tool/remote_fix_integration.sh && chmod +x $remote/tool/remote_fix_integration.sh && bash $remote/tool/remote_fix_integration.sh"

Write-Host ""
Write-Host "联动就绪。App 端：获取数据 -> https://api.imageok.cn -> 注册登录 -> 提交档口" -ForegroundColor Green
