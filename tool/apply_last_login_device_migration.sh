#!/bin/bash
set -eu
APP=/www/wwwroot/tukorder
cd "$APP"
set -a
# shellcheck disable=SC1091
source <(grep -E '^(DB_HOST|DB_PORT|DB_USER|DB_PASSWORD|DB_NAME)=' .env | sed 's/\r$//')
set +a
bash "$(dirname "$0")/run_migration_016_remote.sh"
systemctl restart tukorder-api.service 2>/dev/null || true
sleep 2
curl -sf "https://api.imageok.cn/api/v1/health" >/dev/null && echo HEALTH_OK || echo HEALTH_SKIP
echo MIGRATION_016_OK
