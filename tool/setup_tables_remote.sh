#!/bin/bash
set -euo pipefail
cd /www/wwwroot/tukorder
set -a
# shellcheck disable=SC1091
source .env
set +a

echo "==> DB: ${DB_NAME} @ ${DB_HOST}:${DB_PORT} user=${DB_USER}"

mysql -h"${DB_HOST}" -P"${DB_PORT}" -u"${DB_USER}" -p"${DB_PASSWORD}" -e "SELECT 1 AS connected;" 2>&1

SCHEMA="/www/wwwroot/tukorder/schema.sql"
if [[ ! -f "$SCHEMA" ]]; then
  echo "ERROR: schema.sql not found"
  exit 1
fi

echo "==> Importing $SCHEMA ..."
mysql -h"${DB_HOST}" -P"${DB_PORT}" -u"${DB_USER}" -p"${DB_PASSWORD}" < "$SCHEMA" 2>&1

echo "==> Tables in ${DB_NAME}:"
mysql -h"${DB_HOST}" -P"${DB_PORT}" -u"${DB_USER}" -p"${DB_PASSWORD}" -D"${DB_NAME}" -e "SHOW TABLES;" 2>&1

echo "==> Done."
