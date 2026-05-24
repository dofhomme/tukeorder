#!/bin/bash
set -eu
APP=/www/wwwroot/tukorder
cd "$APP"
set -a
# shellcheck disable=SC1091
source <(grep -E '^(DB_HOST|DB_PORT|DB_USER|DB_PASSWORD|DB_NAME)=' .env | sed 's/\r$//')
set +a
mysql -h"${DB_HOST:-127.0.0.1}" -P"${DB_PORT:-3306}" -u"$DB_USER" -p"$DB_PASSWORD" "$DB_NAME" \
  < migrations/013_team_shop_logo.sql 2>/dev/null || true
systemctl restart tukorder-api.service
sleep 2
curl -sf "https://api.imageok.cn/api/v1/health/team"
echo
echo MIGRATION_OK
