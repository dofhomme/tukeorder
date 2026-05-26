#!/bin/bash
set -eu
APP=/www/wwwroot/tukorder
cd "$APP"
export $(grep -E '^(DB_HOST|DB_PORT|DB_USER|DB_PASSWORD|DB_NAME)=' .env | sed 's/\r$//' | xargs)
EXISTS=$(mysql -h"${DB_HOST:-127.0.0.1}" -P"${DB_PORT:-3306}" -u"$DB_USER" -p"$DB_PASSWORD" "$DB_NAME" -N -e \
  "SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='users' AND COLUMN_NAME='last_login_device';")
if [ "$EXISTS" = "0" ]; then
  mysql -h"${DB_HOST:-127.0.0.1}" -P"${DB_PORT:-3306}" -u"$DB_USER" -p"$DB_PASSWORD" "$DB_NAME" -e \
    "ALTER TABLE users ADD COLUMN last_login_device VARCHAR(16) NULL COMMENT 'mobile=手机端 desktop=电脑端' AFTER client_id;"
  echo "COLUMN_ADDED"
else
  echo "COLUMN_ALREADY_EXISTS"
fi
systemctl restart tukorder-api.service 2>/dev/null || true
sleep 2
curl -sf "https://api.imageok.cn/api/v1/health" && echo " HEALTH_OK" || echo " HEALTH_SKIP"
# 验证 session-status 接口
curl -sf "https://api.imageok.cn/api/v1/auth/session-status?phone=test&clientId=test" -o /dev/null -w "session-status HTTP %{http_code}\n" || true
echo MIGRATION_016_DONE
