#!/bin/bash
# 将 /opt/tukeorder + /opt/tukeorder_src 迁到 /www/wwwroot/tukorder
set -euo pipefail

DEST="/www/wwwroot/tukorder"
OLD="/opt/tukeorder"
OLD_SRC="/opt/tukeorder_src"
SERVICE="tukorder-api.service"

echo "==> Stop old gunicorn"
pkill -f '/opt/tukeorder/venv/bin/gunicorn' 2>/dev/null || true
pkill -f "gunicorn.*127.0.0.1:1314.*wsgi:app" 2>/dev/null || true
sleep 1

echo "==> Prepare $DEST"
mkdir -p "$DEST"
chown www:www "$DEST"

if [[ -d "$OLD" ]]; then
  echo "==> Copy $OLD -> $DEST"
  rsync -a --delete \
    --exclude 'venv' \
    --exclude '__pycache__' \
    --exclude '*.pyc' \
    --exclude 'gunicorn.log' \
    "$OLD/" "$DEST/"
fi

if [[ -d "$OLD_SRC" ]]; then
  echo "==> Merge newer files from $OLD_SRC"
  rsync -a \
    --exclude 'venv' \
    --exclude '__pycache__' \
    --exclude '*.pyc' \
    "$OLD_SRC/" "$DEST/"
fi

# 去掉 Windows CRLF
sed -i 's/\r$//' "$DEST/.env" 2>/dev/null || true

echo "==> Recreate venv at $DEST"
cd "$DEST"
if ! python3 -m venv venv; then
  yum install -y python3-devel gcc 2>/dev/null || true
  python3 -m venv venv
fi
source venv/bin/activate
pip install -q -r requirements-py36.txt -i https://pypi.tuna.tsinghua.edu.cn/simple

mkdir -p logs
chown -R www:www "$DEST"

echo "==> Install systemd $SERVICE"
cat > "/etc/systemd/system/$SERVICE" <<'UNIT'
[Unit]
Description=Tukorder API (图可开单打印)
After=network.target mysqld.service

[Service]
Type=simple
User=www
Group=www
WorkingDirectory=/www/wwwroot/tukorder
Environment=PATH=/www/wwwroot/tukorder/venv/bin
ExecStart=/www/wwwroot/tukorder/venv/bin/gunicorn -w 2 -b 127.0.0.1:1314 --access-logfile /www/wwwroot/tukorder/logs/access.log --error-logfile /www/wwwroot/tukorder/logs/error.log wsgi:app
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable "$SERVICE"
systemctl restart "$SERVICE"
sleep 2

echo "==> Health check"
curl -sf http://127.0.0.1:1314/api/v1/health && echo ""

echo "==> Remove old deploy dirs (backup first)"
TS=$(date +%Y%m%d%H%M%S)
for d in "$OLD" "$OLD_SRC"; do
  if [[ -d "$d" ]]; then
    mv "$d" "${d}.bak.${TS}"
    echo "Backed up $d -> ${d}.bak.${TS}"
  fi
done

echo "==> Done. API root: $DEST"
systemctl status "$SERVICE" --no-pager | head -12
