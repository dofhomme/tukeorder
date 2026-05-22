# App · API · 数据库 联动说明

## 架构

```
[图可开单打印 App]
  默认 https://api.imageok.cn
        │
        ▼
[Nginx api.imageok.cn] → 127.0.0.1:1314
        │
        ▼
[Gunicorn /www/wwwroot/tukorder]  Flask
        │
        ▼
[MySQL] 库/用户: tukorder
  users | stall_applications | user_products
```

## App 操作顺序

1. **我的 → 获取数据**
2. 平台地址：`https://api.imageok.cn`（已默认）
3. **注册** 或 **登录**（绑定本机 clientId）
4. **提交档口**（网商园链接）
5. 管理员上传商品并审核 **approved**
6. **下载商品数据** → 写入 App 本地 SQLite

## Cursor SSH 连接服务器

1. `Ctrl+Shift+P` → **Remote-SSH: Connect to Host**
2. 选择 **myserver**（`C:\Users\85409\.ssh\config`）
3. 远程终端执行：

```bash
bash /www/wwwroot/tukorder/tool/remote_fix_integration.sh
```

或在本机 PowerShell：

```powershell
pwsh tool/ssh_link_app_api.ps1
```

## 自检命令

```bash
curl https://api.imageok.cn/api/v1/health
curl https://api.imageok.cn/api/v1/health/db
```

`health/db` 返回 `users` 数量即表示 API 已连上 MySQL。

## 常见问题

| 现象 | 处理 |
|------|------|
| 502 Bad Gateway | API 未监听 1314，运行 `remote_fix_integration.sh` |
| 请先注册 | App 需先登录/注册 |
| 数据库连接失败 | 宝塔核对库名 `tukorder`、密码与 `.env` 一致 |
| Access denied MySQL | `.env` 中 `DB_USER`/`DB_NAME` 应为 `tukorder` |
