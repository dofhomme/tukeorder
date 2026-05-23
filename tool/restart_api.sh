#!/bin/bash
# 在服务器上重启 API（/www/wwwroot/tukorder）
set -e
systemctl restart tukorder-api.service
sleep 1
curl -sf http://127.0.0.1:1314/api/v1/health && echo ""
systemctl status tukorder-api.service --no-pager | head -10
