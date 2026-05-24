<#
.SYNOPSIS
    通过 SSH 别名 myserver 部署 API 到 /www/wwwroot/tukorder

.PARAMETER MysqlRootPassword
    宝塔 MySQL root 密码（用于建库建表）。也可稍后在服务器手动导入 schema.sql

.EXAMPLE
    pwsh tool/deploy_to_server.ps1
    pwsh tool/deploy_to_server.ps1 -MysqlRootPassword "你的密码"
#>

param(
    [string]$MysqlRootPassword = "",
    [string]$SshHost = "myserver"
)

$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..')
$serverDir = Join-Path $root 'server'
$remote = "/www/wwwroot/tukorder"

Write-Host "目标: ssh $SshHost -> $remote" -ForegroundColor Cyan

ssh $SshHost "mkdir -p $remote/logs $remote/tool && chown -R www:www $remote"
scp -r "$serverDir\*" "${SshHost}:${remote}/"
scp "$root\tool\restart_api.sh" "${SshHost}:${remote}/tool/restart_api.sh"
scp "$root\tool\remote_fix_integration.sh" "${SshHost}:${remote}/tool/remote_fix_integration.sh"
scp "$root\tool\apply_app_prefs_migration.sh" "${SshHost}:${remote}/tool/apply_app_prefs_migration.sh"

$remoteScript = @'
set -e
cd REMOTE_PLACEHOLDER
sed -i 's/\r$//' .env 2>/dev/null || true
if ! test -f venv/bin/gunicorn; then
  python3 -m venv venv || (yum install -y python3-devel gcc 2>/dev/null; python3 -m venv venv)
  source venv/bin/activate
  pip install -r requirements-py36.txt -i https://pypi.tuna.tsinghua.edu.cn/simple
fi
if [ ! -f .env ]; then
  cp .env.example .env
  sed -i 's/请设置强密码/'"$(openssl rand -hex 8)"'/' .env
  sed -i 's/请换成随机长字符串/'"$(openssl rand -hex 16)"'/' .env
  sed -i 's/请设置管理员密钥/'"$(openssl rand -hex 12)"'/' .env
fi
chown -R www:www .
if systemctl is-active tukorder-api.service >/dev/null 2>&1; then
  systemctl restart tukorder-api.service
else
  echo '提示: 首次部署请运行 bash tool/migrate_to_wwwroot.sh 或安装 systemd 服务'
fi
sed -i 's/\r$//' tool/apply_app_prefs_migration.sh 2>/dev/null || true
bash tool/apply_app_prefs_migration.sh 2>/dev/null || true
echo DEPLOY_FILES_OK
'@ -replace 'REMOTE_PLACEHOLDER', $remote

ssh $SshHost $remoteScript

if ($MysqlRootPassword) {
    $schema = Join-Path $serverDir 'schema.sql'
    scp $schema "${SshHost}:/tmp/tukorder_schema.sql"
    ssh $SshHost "mysql -utukorder -p\$(grep DB_PASSWORD $remote/.env | cut -d= -f2) tukorder < /tmp/tukorder_schema.sql && echo DB_OK"
}

Write-Host ''
Write-Host 'Deploy OK.' -ForegroundColor Green
Write-Host ('  ssh ' + $SshHost)
Write-Host ('  cd ' + $remote)
Write-Host '  bash tool/remote_fix_integration.sh'
