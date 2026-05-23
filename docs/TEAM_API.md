# 团队功能 API

## 账号规则

| 角色 | 如何获得账号 |
|------|----------------|
| **老板**（每店仅 1 个） | App 登录页 **自助注册** |
| **成员**（可多个） | 仅老板在 **我的团队 → 邀请其他人加入** 中创建，**不能自助注册** |

老板注册后，在 **我的 → 我的团队** 中：

1. **上传商品 / 店铺设置 / 分类** 到云端
2. **创建团队成员**（手机号 + 初始密码 + 显示名）
3. 成员用老板分配的账号 **登录**，自动 **同步老板数据** 到本机

公开接口 `POST /api/v1/auth/register` 仅创建老板账号；`role=member` 会被拒绝。

## 数据库迁移

在服务器 MySQL 执行：

```bash
mysql -u root -p tukorder < server/schema_team.sql
```

## 主要接口

| 接口 | 说明 |
|------|------|
| `GET /api/v1/team/me?clientId=` | 当前角色 owner / member |
| `POST /api/v1/team/member/register` | 老板注册成员 |
| `GET /api/v1/team/members?clientId=` | 老板查看成员列表 |
| `DELETE /api/v1/team/members/{id}?clientId=` | 老板移除成员 |
| `PUT /api/v1/team/member/name` | 成员改自己的显示名 |
| `POST /api/v1/team/catalog/upload` | 老板上传本机商品 |
| `GET /api/v1/team/catalog?clientId=` | 拉取团队商品 |
| `POST /api/v1/team/shop/upload` | 老板上传店铺设置 |
| `GET /api/v1/team/shop?clientId=` | 拉取店铺设置 |
| `POST /api/v1/team/categories/upload` | 老板上传分类列表 |
| `GET /api/v1/team/categories?clientId=` | 拉取团队分类 |
| `POST /api/v1/team/orders` | 上传开单记录 |
| `GET /api/v1/team/orders?clientId=` | 老板看全部 / 成员只看自己的 |
| `DELETE /api/v1/team/orders/{id}?clientId=` | 删除（成员仅自己的） |

登录/注册响应已增加 `team` 字段。

## 成员权限（App 端）

| 功能 | 老板 | 成员 |
|------|------|------|
| 开单 | ✓ | ✓ |
| 添加客户 | ✓ | ✗ |
| 增删改商品 | ✓ | ✗ |
| 全部订单 | ✓ | ✗（仅自己的） |
| 删订单 | 全部 | 仅自己的 |
| 店铺设置 | ✓ | 只读 |
| 改自己显示名 | — | ✓ |
