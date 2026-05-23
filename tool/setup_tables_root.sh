#!/bin/bash
set -e
cd /www/wwwroot/tukorder
sed -i 's/\r$//' .env 2>/dev/null || true
set -a
source .env
set +a

ROOT_PWD=""
if [[ -f /www/server/panel/ssl/root_password.pl ]]; then
  ROOT_PWD=$(head -1 /www/server/panel/ssl/root_password.pl | tr -d '\r\n')
fi
if [[ -z "$ROOT_PWD" ]] && command -v btpython >/dev/null; then
  ROOT_PWD=$(btpython /www/wwwroot/tukorder/tool/bt_get_mysql_root.py 2>/dev/null || true)
fi

SCHEMA="/www/wwwroot/tukorder/schema.sql"

echo "==> Try app user ${DB_USER} ..."
if mysql -h"${DB_HOST}" -P"${DB_PORT}" -u"${DB_USER}" -p"${DB_PASSWORD}" -e "SELECT 1;" 2>/dev/null; then
  echo "==> Import schema as ${DB_USER}"
  mysql -h"${DB_HOST}" -P"${DB_PORT}" -u"${DB_USER}" -p"${DB_PASSWORD}" < "$SCHEMA"
  mysql -h"${DB_HOST}" -P"${DB_PORT}" -u"${DB_USER}" -p"${DB_PASSWORD}" -D"${DB_NAME}" -e "SHOW TABLES;"
  exit 0
fi

echo "==> App user failed, try root ..."
for rp in "$ROOT_PWD" "admin"; do
  [[ -z "$rp" ]] && continue
  if mysql -uroot -p"$rp" -e "SELECT 1;" 2>/dev/null; then
    echo "==> Root OK, ensure user/db and import"
    mysql -uroot -p"$rp" <<EOSQL
CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\` DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '${DB_USER}'@'localhost' IDENTIFIED BY '${DB_PASSWORD}';
CREATE USER IF NOT EXISTS '${DB_USER}'@'127.0.0.1' IDENTIFIED BY '${DB_PASSWORD}';
GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'localhost';
GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'127.0.0.1';
FLUSH PRIVILEGES;
EOSQL
    mysql -uroot -p"$rp" < "$SCHEMA"
    mysql -uroot -p"$rp" -D"${DB_NAME}" -e "SHOW TABLES;"
    echo "==> Grant done. Test app user:"
    mysql -h"${DB_HOST}" -P"${DB_PORT}" -u"${DB_USER}" -p"${DB_PASSWORD}" -D"${DB_NAME}" -e "SHOW TABLES;"
    exit 0
  fi
done

echo "ERROR: Cannot connect as ${DB_USER} or root. Check .env password matches Baota MySQL user."
exit 1
