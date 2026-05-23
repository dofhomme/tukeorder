#!/bin/bash
# 在服务器 /www/wwwroot/tukorder 执行：导入团队表 + 重启 API + 自检
set -euo pipefail
APP=/www/wwwroot/tukorder
cd "$APP"

if [[ ! -f .env ]]; then
  echo "ERROR: $APP/.env 不存在，请先部署基础 API"
  exit 1
fi

# shellcheck disable=SC1091
set -a
source <(grep -E '^(DB_HOST|DB_PORT|DB_USER|DB_PASSWORD|DB_NAME)=' .env | sed 's/\r$//')
set +a

echo "==> MySQL: import schema_team.sql"
mysql -h"${DB_HOST:-127.0.0.1}" -P"${DB_PORT:-3306}" -u"$DB_USER" -p"$DB_PASSWORD" "$DB_NAME" < schema_team.sql

echo "==> Restart API"
systemctl restart tukorder-api.service
sleep 2
systemctl is-active tukorder-api.service

echo "==> Local health"
curl -sf "http://127.0.0.1:1314/api/v1/health" && echo ""
curl -sf "http://127.0.0.1:1314/api/v1/health/db" && echo ""
curl -sf "http://127.0.0.1:1314/api/v1/health/team" && echo ""

echo "==> Public health"
curl -sf "https://api.imageok.cn/api/v1/health/team" && echo ""
curl -sf -o /dev/null -w "team/me HTTP %{http_code}\n" \
  "https://api.imageok.cn/api/v1/team/me?clientId=00000000-0000-0000-0000-000000000001"

echo "TEAM_DEPLOY_OK"
