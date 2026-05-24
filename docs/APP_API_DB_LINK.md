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
  users | team_members | team_products | team_shop_settings
  team_product_categories | team_orders | team_app_prefs
```

> 历史的 `stall_applications` / `user_products` 表与网商园档口流程已下线，
> 部署时执行 `server/migrations/015_drop_stall_wsy.sql` 完成清理。

## App 操作顺序

1. **注册 / 登录**（绑定本机 clientId，平台地址默认 `https://api.imageok.cn`）
2. **店铺设置**：填店名、Logo、地址、电话
3. **同步云端数据**：商品、分类、店铺、订单、个人设置在本地与云端双向同步
4. 老板可在「团队」页邀请成员账号；成员登录后看到的是老板的商品库与订单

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
curl https://api.imageok.cn/api/v1/health/team
```

- `health/db` 返回 `users` 数量即表示 API 已连上 MySQL。
- `health/team` 返回 `teamApiDeployed=true` 与 `tablesOk=true` 即表示团队表迁移完成。

## 常见问题

| 现象 | 处理 |
|------|------|
| 502 Bad Gateway | API 未监听 1314，运行 `remote_fix_integration.sh` |
| 请先注册 | App 需先登录/注册 |
| 数据库连接失败 | 宝塔核对库名 `tukorder`、密码与 `.env` 一致 |
| Access denied MySQL | `.env` 中 `DB_USER`/`DB_NAME` 应为 `tukorder` |
| `missingTables` 不为空 | 依次执行 `server/schema.sql` 与 `server/migrations/*.sql` |
