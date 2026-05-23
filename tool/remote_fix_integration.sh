#!/bin/bash
# 一键修复 App <-> API <-> MySQL 联动（在服务器上执行）
# Cursor: Remote-SSH 连 myserver 后: bash /www/wwwroot/tukorder/tool/remote_fix_integration.sh

set -euo pipefail

APP="/www/wwwroot/tukorder"
PORT="1314"
SERVICE="tukorder-api.service"
NGINX="/www/server/panel/vhost/nginx/api.imageok.cn.conf"

echo "========== 1. 环境 .env =========="
cd "$APP"
sed -i 's/\r$//' .env 2>/dev/null || true
# 库名/用户统一为 tukorder
sed -i 's/DB_USER=tukeorder/DB_USER=tukorder/' .env
sed -i 's/DB_NAME=tukeorder/DB_NAME=tukorder/' .env
grep -E '^DB_|^SECRET' .env | sed 's/PASSWORD=.*/PASSWORD=***/'

echo "========== 2. MySQL 连通 =========="
set -a
source .env
set +a
mysql -h"$DB_HOST" -P"$DB_PORT" -u"$DB_USER" -p"$DB_PASSWORD" -e "USE $DB_NAME; SHOW TABLES;" 2>&1 | head -10

echo "========== 3. systemd 端口 $PORT =========="
cat > "/etc/systemd/system/$SERVICE" <<UNIT
[Unit]
Description=Tukorder API
After=network.target mysqld.service

[Service]
Type=simple
User=www
Group=www
WorkingDirectory=$APP
Environment=PATH=$APP/venv/bin
ExecStart=$APP/venv/bin/gunicorn -w 2 -b 127.0.0.1:$PORT --access-logfile $APP/logs/access.log --error-logfile $APP/logs/error.log wsgi:app
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
UNIT

pkill -f 'gunicorn.*wsgi:app' 2>/dev/null || true
sleep 1
mkdir -p "$APP/logs"
chown -R www:www "$APP"

if [[ ! -x "$APP/venv/bin/gunicorn" ]]; then
  python3 -m venv venv
  source venv/bin/activate
  pip install -r requirements-py36.txt -i https://pypi.tuna.tsinghua.edu.cn/simple
fi

systemctl daemon-reload
systemctl enable "$SERVICE"
systemctl restart "$SERVICE"
sleep 2

echo "========== 4. Nginx 反代 =========="
if [[ -f "$NGINX" ]]; then
  sed -i "s|proxy_pass http://127.0.0.1:[0-9]*|proxy_pass http://127.0.0.1:$PORT|g" "$NGINX"
  sed -i "s|proxy_pass http://localhost:[0-9]*|proxy_pass http://127.0.0.1:$PORT|g" "$NGINX"
  nginx -t && (systemctl reload nginx 2>/dev/null || /etc/init.d/nginx reload)
fi

echo "========== 5. API 自检 =========="
curl -sf "http://127.0.0.1:$PORT/api/v1/health" && echo ""
curl -sf "http://127.0.0.1:$PORT/api/v1/health/db" && echo ""
curl -sf "https://api.imageok.cn/api/v1/health" && echo "" || echo "WARN: 公网 health 失败"
curl -sf "https://api.imageok.cn/api/v1/health/db" && echo "" || echo "WARN: 公网 health/db 失败"

echo "========== 6. 联动测试（注册+档口） =========="
CID="test-link-$(date +%s)"
PHONE="1390000$(printf '%04d' $((RANDOM%10000)))"
curl -sf -X POST "http://127.0.0.1:$PORT/api/v1/auth/register" \
  -H 'Content-Type: application/json' \
  -d "{\"phone\":\"$PHONE\",\"password\":\"test123456\",\"clientId\":\"$CID\"}" && echo ""
curl -sf -X POST "http://127.0.0.1:$PORT/api/v1/stall/apply" \
  -H 'Content-Type: application/json' \
  -d "{\"clientId\":\"$CID\",\"stallUrl\":\"https://www.wsy.com/113154\",\"stallId\":\"113154\"}" && echo ""

mysql -h"$DB_HOST" -u"$DB_USER" -p"$DB_PASSWORD" "$DB_NAME" -e \
  "SELECT u.phone, s.stall_url, s.status FROM users u JOIN stall_applications s ON s.user_id=u.id WHERE u.client_id='$CID' LIMIT 1;" 2>/dev/null

systemctl status "$SERVICE" --no-pager | head -8
echo "DONE — App 平台地址填: https://api.imageok.cn"
