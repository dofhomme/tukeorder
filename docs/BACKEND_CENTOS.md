# CentOS 7.9 搭建远程数据库与 API 后台

适用环境：**CentOS 7.9 x86_64，Python 3.7.9**，为「图可开单打印」App 提供：

- 用户注册 / 登录（手机号 + 密码 + clientId 绑定）
- 团队管理：店主邀请成员，共享商品库、订单、店铺设置
- 团队商品 / 订单 / 个人偏好的双向云同步
- 应用自动更新（App 内拉取最新 APK）

后端代码目录：`server/`  
数据库脚本：`server/schema.sql` + `server/schema_team.sql` + `server/migrations/*.sql`

> 历史的「网商园档口申请」逻辑已下线，部署时执行
> `server/migrations/015_drop_stall_wsy.sql` 即可清理废弃表。

---

## 一、架构示意

**服务器目录（宝塔 wwwroot）：** `/www/wwwroot/tukorder`  
**MySQL 库/用户：** `tukorder`  
**API 进程：** `systemctl status tukorder-api` → `127.0.0.1:1314`  
**公网域名：** `https://api.imageok.cn`（Nginx 反代到 1314）

```
[用户手机 App]
    │  HTTPS（Nginx 反代）
    ▼
/www/wwwroot/tukorder
    Gunicorn :1314  (tukorder-api.service, 用户 www)
    Flask app/  +  .env
         │
         ▼
    MySQL tukorder @ 127.0.0.1:3306
    表: users | team_members | team_products | team_shop_settings
         team_product_categories | team_orders | team_app_prefs | admins
```

**业务链路：**

1. App 注册/登录 → `POST /api/v1/auth/register | login`
2. 老板自动成为团队 owner；可邀请成员 → `POST /api/v1/team/member/register`
3. 双端同步 → `POST/GET /api/v1/team/catalog | shop | orders | app-prefs`
4. App 内更新 → `GET /api/v1/app/version`、`GET /api/v1/app/apk`

---

## 二、安装 MariaDB（推荐，CentOS 7 自带源）

以 **root** SSH 登录服务器后执行：

```bash
sudo yum install -y mariadb-server mariadb
sudo systemctl enable mariadb
sudo systemctl start mariadb
sudo mysql_secure_installation
```

### 创建业务库和用户

```bash
sudo mysql -u root -p
```

在 MySQL 里执行（**密码请改成你自己的强密码**）：

```sql
CREATE DATABASE tukorder DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

CREATE USER 'tukorder'@'localhost' IDENTIFIED BY '你的强密码';
GRANT ALL PRIVILEGES ON tukorder.* TO 'tukorder'@'localhost';
FLUSH PRIVILEGES;
EXIT;
```

### 导入表结构

```bash
cd /www/wwwroot/tukorder
mysql -u tukorder -p tukorder < server/schema.sql
mysql -u tukorder -p tukorder < server/schema_team.sql
# 按序执行所有 migrations（含废弃表清理）
for f in server/migrations/*.sql; do
  mysql -u tukorder -p tukorder < "$f"
done
```

验证：

```bash
mysql -u tukorder -p -e "USE tukorder; SHOW TABLES;"
```

应看到：`users`、`admins`、以及若干 `team_*` 表。

---

## 三、安装 Python 3.7 与依赖

```bash
python3 --version   # 应显示 3.7.x
sudo yum install -y gcc python3-devel

cd /www/wwwroot/tukorder
python3 -m venv venv
source venv/bin/activate
pip install -r requirements-py36.txt -i https://pypi.tuna.tsinghua.edu.cn/simple
```

### 配置文件

```bash
cp .env.example .env
vi .env
```

必填项：

| 变量 | 说明 |
|------|------|
| `SECRET_KEY` | 随机长字符串（生产环境必须改） |
| `DB_*` | 上一步 MariaDB 账号 |
| `ADMIN_TOKEN` | Bearer 鉴权的管理员密钥 |
| `ADMIN_PHONE` | App 内管理员的手机号（默认 13429142148） |

### 本机试跑

```bash
source venv/bin/activate
python3 wsgi.py
curl http://127.0.0.1:1314/api/v1/health
curl http://127.0.0.1:1314/api/v1/health/db
curl http://127.0.0.1:1314/api/v1/health/team
```

---

## 四、用 Gunicorn + systemd 常驻

项目已自带 `server/tukorder-api.service`：

```bash
sudo cp /www/wwwroot/tukorder/tukorder-api.service /etc/systemd/system/tukorder-api.service
sudo systemctl daemon-reload
sudo systemctl enable tukorder-api
sudo systemctl start tukorder-api
sudo systemctl status tukorder-api
```

---

## 五、Nginx 反向代理（HTTPS）

```bash
sudo yum install -y nginx
sudo vi /etc/nginx/conf.d/tukorder.conf
```

示例（已用 `api.imageok.cn` 反代到 1314）：

```nginx
server {
    listen 443 ssl;
    server_name api.imageok.cn;
    location / {
        proxy_pass http://127.0.0.1:1314;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
    }
}
```

```bash
sudo nginx -t
sudo systemctl enable nginx
sudo systemctl restart nginx
sudo firewall-cmd --permanent --add-service=http
sudo firewall-cmd --permanent --add-service=https
sudo firewall-cmd --reload
```

App 里平台地址填：`https://api.imageok.cn`（无末尾斜杠，默认已写）。

---

## 六、APK 下载链路

CI 构建完成的 `tukorder.apk` 会通过 `scp` 推到
`/www/wwwroot/tukorder/downloads/tukorder.apk`，由 Flask 提供两个等价路由：

- `GET https://api.imageok.cn/downloads/tukorder.apk`
- `GET https://api.imageok.cn/api/v1/app/apk`

版本元数据：

- `GET https://api.imageok.cn/api/v1/app/version`
  - 读取 `server/app_version.json` + 环境变量覆盖
  - App 启动后比对本机 build 号 → 弹更新提示

---

## 七、远程连接与安全建议

| 项 | 建议 |
|----|------|
| MariaDB | **不要**对公网开放 3306；只本机 `127.0.0.1` |
| API | 只通过 **HTTPS** 暴露 443 |
| 密码 | `DB_PASSWORD`、`ADMIN_TOKEN` 用长随机串 |
| 备份 | `mysqldump -u tukorder -p tukorder > backup.sql` 每日 cron |
| 服务名 | `tukorder-api.service` |
| `.env` | 已加入 `.gitignore`，**勿提交** |

若必须从本机用 Navicat 连数据库，请用 **SSH 隧道**，不要直接把 3306 暴露在公网。

---

## 八、常见问题

**Q: CentOS 7 没有 Python 3.7？**  
`yum install centos-release-scl` + `rh-python37` 或编译安装 3.7.9，再创建 venv。

**Q: `pip install` 失败？**  
加国内源：`-i https://pypi.tuna.tsinghua.edu.cn/simple`

**Q: App 同步提示「请先登录」？**  
注册 / 登录接口必须带 `clientId`，且首次请求会把 `clientId` 与 `users.client_id` 绑定。

**Q: 想升级 MySQL 8 或迁移到云数据库？**  
改 `.env` 中的 `DB_HOST/PORT/USER/PASSWORD`，重启 `tukorder-api`。

**Q: 部署后 `/api/v1/health/team` 报 `missingTables`？**  
表示某个 `team_*` 表未迁移，按本文「二、导入表结构」重跑相应 `migrations/*.sql`。
