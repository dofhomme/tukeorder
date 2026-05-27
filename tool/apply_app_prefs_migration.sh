#!/bin/bash
set -eu
APP=/www/wwwroot/tukorder
cd "$APP"
set -a
# shellcheck disable=SC1091
source <(grep -E '^(DB_HOST|DB_PORT|DB_USER|DB_PASSWORD|DB_NAME)=' .env | sed 's/\r$//')
set +a
mysql -h"${DB_HOST:-127.0.0.1}" -P"${DB_PORT:-3306}" -u"$DB_USER" -p"$DB_PASSWORD" "$DB_NAME" \
  < migrations/014_team_app_prefs.sql
bash "$(dirname "$0")/run_migration_016_remote.sh" || true
systemctl restart tukorder-api.service
sleep 2
curl -sf "https://api.imageok.cn/api/v1/health/team"
echo
curl -s -o /dev/null -w "team/prefs HTTP %{http_code}\n" \
  "https://api.imageok.cn/api/v1/team/prefs?clientId=00000000-0000-0000-0000-000000000001"
echo MIGRATION_014_OK
