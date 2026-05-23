#!/bin/bash
# 在服务器上执行：将 API 改为 1314 并确保 systemd + Nginx 可用
# 用法: bash /www/wwwroot/tukorder/tool/fix_api_port_1314.sh

set -euo pipefail

APP_ROOT="/www/wwwroot/tukorder"
SERVICE="tukorder-api.service"
PORT="1314"
NGINX_CONF="/www/server/panel/vhost/nginx/api.imageok.cn.conf"

echo "==> Stop old gunicorn (5000 / 1314)"
pkill -f 'gunicorn.*wsgi:app' 2>/dev/null || true
sleep 1

echo "==> Update systemd to port $PORT"
cat > "/etc/systemd/system/$SERVICE" <<UNIT
[Unit]
Description=Tukorder API (图可开单打印)
After=network.target mysqld.service

[Service]
Type=simple
User=www
Group=www
WorkingDirectory=$APP_ROOT
Environment=PATH=$APP_ROOT/venv/bin
ExecStart=$APP_ROOT/venv/bin/gunicorn -w 2 -b 127.0.0.1:$PORT --access-logfile $APP_ROOT/logs/access.log --error-logfile $APP_ROOT/logs/error.log wsgi:app
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
UNIT

cp "/etc/systemd/system/$SERVICE" "$APP_ROOT/tukorder-api.service"

if [[ ! -d "$APP_ROOT/venv" ]]; then
  echo "==> Create venv"
  cd "$APP_ROOT"
  python3 -m venv venv
  source venv/bin/activate
  pip install -r requirements-py36.txt -i https://pypi.tuna.tsinghua.edu.cn/simple
fi

mkdir -p "$APP_ROOT/logs"
chown -R www:www "$APP_ROOT"
sed -i 's/\r$//' "$APP_ROOT/.env" 2>/dev/null || true

systemctl daemon-reload
systemctl enable "$SERVICE"
systemctl restart "$SERVICE"
sleep 2

echo "==> Local health"
curl -sf "http://127.0.0.1:$PORT/api/v1/health" && echo ""

if [[ -f "$NGINX_CONF" ]]; then
  echo "==> Fix Nginx proxy_pass -> $PORT"
  sed -i "s|proxy_pass http://127.0.0.1:[0-9]*|proxy_pass http://127.0.0.1:$PORT|g" "$NGINX_CONF"
  sed -i "s|proxy_pass http://localhost:[0-9]*|proxy_pass http://127.0.0.1:$PORT|g" "$NGINX_CONF"
  nginx -t && (systemctl reload nginx 2>/dev/null || /etc/init.d/nginx reload)
fi

echo "==> Public health (may need DNS/SSL)"
curl -sf "https://api.imageok.cn/api/v1/health" && echo "" || echo "WARN: https still failing, check nginx/ssl"

systemctl status "$SERVICE" --no-pager | head -12
echo "DONE"
