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
echo MIGRATION_016_DONE
