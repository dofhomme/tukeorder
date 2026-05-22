# CentOS 7.9 搭建远程数据库与 API 后台

适用环境：**CentOS 7.9 x86_64，Python 3.7.9**，为「图可开单打印」App 提供：

- 用户注册 / 登录
- 提交网商园档口链接
- 管理员手动采集后上传货号+批价（**货号去重**）
- 用户审核通过后从平台下载商品

后端代码目录：`server/`  
数据库脚本：`server/schema.sql`

---

## 一、架构示意

**服务器目录（宝塔 wwwroot）：** `/www/wwwroot/tukorder`  
**MySQL 库/用户：** `tukorder`  
**API 进程：** `systemctl status tukorder-api` → `127.0.0.1:1314`  
**公网域名：** `https://api.imageok.cn`（Nginx 反代到 1314）

```
[用户手机 App]
    │  HTTPS（Nginx 反代，待配置域名）
    ▼
/www/wwwroot/tukorder
    Gunicorn :1314  (tukorder-api.service, 用户 www)
    Flask app/  +  .env
         │
         ▼
    MySQL tukorder @ 127.0.0.1:3306
    表: users | stall_applications | user_products | admins
```

**业务链路：**

1. App 注册/登录 → `POST /api/v1/auth/register|login`
2. 提交档口 → `POST /api/v1/stall/apply`（待审核）
3. 管理员电脑 `admin_collect_wsy.ps1` → `POST /api/v1/admin/products/upload` → 改 `approved`
4. App 下载商品 → `GET /api/v1/products?clientId=`

管理员在**自己电脑**用 `tool/admin_collect_wsy.ps1` 采集网商园 → 得到 `products.json` → 调用管理接口上传到服务器。

---

## 二、安装 MariaDB（推荐，CentOS 7 自带源）

以 **root** SSH 登录服务器后执行：

```bash
# 1. 安装
sudo yum install -y mariadb-server mariadb

# 2. 开机自启并启动
sudo systemctl enable mariadb
sudo systemctl start mariadb

# 3. 安全初始化（设置 root 密码、删除测试库）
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

把项目里的 `server/schema.sql` 上传到服务器，例如 `/www/wwwroot/tukorder/schema.sql`：

```bash
mysql -u tukorder -p tukorder < /www/wwwroot/tukorder/schema.sql
```

验证：

```bash
mysql -u tukorder -p -e "USE tukorder; SHOW TABLES;"
```

应看到：`users`、`stall_applications`、`user_products`、`admins`。

---

## 三、安装 Python 3.7 与依赖

CentOS 7 若已有 **Python 3.7.9**，可跳过编译。

```bash
python3 --version   # 应显示 3.7.x

sudo yum install -y gcc python3-devel

# 上传 server 目录到 /www/wwwroot/tukorder
cd /www/wwwroot/tukorder
python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt -i https://pypi.tuna.tsinghua.edu.cn/simple
```

### 配置文件

```bash
cp .env.example .env
vi .env
```

必填项：

| 变量 | 说明 |
|------|------|
| `SECRET_KEY` | 随机长字符串 |
| `DB_*` | 上一步 MariaDB 账号 |
| `ADMIN_TOKEN` | 管理员上传商品用的密钥 |

### 本机试跑

```bash
source venv/bin/activate
python3 wsgi.py
# 另开终端测试
curl http://127.0.0.1:1314/api/v1/health
curl https://api.imageok.cn/api/v1/health
```

---

## 四、用 Gunicorn + systemd 常驻

```bash
项目已自带 `server/tukorder-api.service`，复制到服务器即可：

```bash
sudo cp /www/wwwroot/tukorder/tukorder-api.service /etc/systemd/system/tukorder-api.service
sudo systemctl daemon-reload
sudo systemctl enable tukorder-api
sudo systemctl start tukorder-api
sudo systemctl status tukorder-api
```

（首次从 `/opt/tukeorder` 迁移可执行：`bash tool/migrate_to_wwwroot.sh`）

---

## 五、Nginx 反向代理（HTTPS）

```bash
sudo yum install -y nginx
sudo vi /etc/nginx/conf.d/tukeorder.conf
```

当前已用 **`api.imageok.cn`** 反代到 `127.0.0.1:1314`（宝塔站点配置）。示例：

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
```

防火墙放行：

```bash
sudo firewall-cmd --permanent --add-service=http
sudo firewall-cmd --permanent --add-service=https
sudo firewall-cmd --reload
```

App 里「平台服务地址」填：`https://api.imageok.cn`（无末尾斜杠）。

---

## 六、业务流程（你与管理员）

### 1. 用户（App）

1. 注册：`POST /api/v1/auth/register`（phone + password + clientId）
2. 登录：`POST /api/v1/auth/login`
3. 提交档口：`POST /api/v1/stall/apply`
4. 刷新状态：`GET /api/v1/stall/status?clientId=`
5. 状态为 `approved` 后：`GET /api/v1/products?clientId=` 下载

> 当前 App 已支持 3～5（档口+下载）；**注册登录界面**可下一步接到同一平台地址。

### 2. 管理员（你）

**采集（在你电脑，已登录网商园）：**

```powershell
$env:WSY_COOKIE = "..."
pwsh tool/admin_collect_wsy.ps1 -StallUrl "https://www.wsy.com/113154" -OutFile products.json
```

**标记采集中：**

```bash
curl -X POST https://api.你的域名.com/api/v1/admin/stall/status \
  -H "Authorization: Bearer 你的ADMIN_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"clientId":"用户App里的本机编号","status":"collecting","message":"正在采集"}'
```

**上传商品（自动按货号去重）：**

```bash
curl -X POST https://api.你的域名.com/api/v1/admin/products/upload \
  -H "Authorization: Bearer 你的ADMIN_TOKEN" \
  -H "Content-Type: application/json" \
  -d "{\"clientId\":\"用户本机编号\",\"products\":$(cat products.json)}"
```

上传成功后会自动把该用户最新档口申请设为 `approved`。

**查看待处理列表：**

```bash
curl "https://api.你的域名.com/api/v1/admin/stalls?status=pending" \
  -H "Authorization: Bearer 你的ADMIN_TOKEN"
```

---

## 七、货号去重说明

- 数据库表 `user_products` 有唯一约束：`UNIQUE(user_id, code)`
- 上传接口在写入前用字典 **按货号合并**，同一货号多次出现只保留**最后一次**批价
- `INSERT ... ON DUPLICATE KEY UPDATE` 保证重复上传同一货号只更新价格，不增加重复行

---

## 八、远程连接与安全建议

| 项 | 建议 |
|----|------|
| MariaDB | **不要**对公网开放 3306；只本机 `127.0.0.1` |
| API | 只通过 **HTTPS** 暴露 443 |
| 密码 | `DB_PASSWORD`、`ADMIN_TOKEN` 用长随机串 |
| 备份 | `mysqldump -u tukorder -p tukorder > backup.sql` 每日 cron |
| API 目录 | `/www/wwwroot/tukorder` |
| 服务名 | `tukorder-api.service` |

若必须从你本机用 Navicat 连数据库，请用 **SSH 隧道**，不要直接把 3306 暴露在公网。

---

## 九、常见问题

**Q: CentOS 7 没有 Python 3.7？**  
用 `yum install centos-release-scl` + `rh-python37` 或编译安装 3.7.9，再创建 venv。

**Q: `pip install` 失败？**  
加国内源：`-i https://pypi.tuna.tsinghua.edu.cn/simple`

**Q: App 提示「本机编号未绑定用户」？**  
用户须先调用注册接口，且 `clientId` 与 App 显示的「本机编号」一致。

**Q: 能否用 MySQL 8 云数据库？**  
可以。把 `DB_HOST` 改为云数据库地址，并在云安全组放行服务器出口 IP 访问 3306。

---

## 十、下一步（App 对接）

1. App「获取数据」→ 平台地址填你的 `https://api.xxx.com`
2. 增加注册/登录页，调用 `/api/v1/auth/register`、`/api/v1/auth/login`
3. 提交档口前先登录，保证 `clientId` 已绑定用户

API 明细见 [STALL_SYNC_API.md](./STALL_SYNC_API.md)。
