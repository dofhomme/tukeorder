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
echo MIGRATION_014_OK
