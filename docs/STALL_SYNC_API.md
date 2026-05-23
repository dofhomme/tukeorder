# 档口商品同步 · 平台 API 约定

App **不**在客户端登录或采集网商园。流程如下：

1. 用户在 App 提交档口链接（如 `https://www.wsy.com/113154`）
2. 管理员在电脑登录网商园，采集该档口 **货号 + 批价**
3. 管理员将数据上传到平台，并将该用户审核为 **已通过**
4. 用户在 App 点击「下载商品数据」，从平台拉取 JSON 写入本地库

## 基础地址

由 App「获取数据」页配置，生产环境：`https://api.imageok.cn`（不要末尾 `/`；Nginx 反代 `127.0.0.1:1314`）

**CentOS 7 从零部署**：见 [BACKEND_CENTOS.md](./BACKEND_CENTOS.md)（MariaDB + Python 后台）。

## 0. 注册 / 登录（须先完成，再提交档口）

App 已在「获取数据」页实现：**登录 / 注册** → 再 **提交档口** → **刷新状态** → **下载商品**。  
默认平台地址：`https://api.imageok.cn`

`POST /api/v1/auth/register`

```json
{ "phone": "13800138000", "password": "******", "clientId": "App本机UUID" }
```

`POST /api/v1/auth/login`

```json
{ "phone": "13800138000", "password": "******", "clientId": "App本机UUID" }
```

## 1. 提交档口

`POST /api/v1/stall/apply`

请求体：

```json
{
  "clientId": "设备唯一 UUID",
  "stallUrl": "https://www.wsy.com/113154",
  "stallId": "113154",
  "remark": "可选备注"
}
```

响应示例：

```json
{
  "code": 0,
  "data": {
    "clientId": "...",
    "stallUrl": "https://www.wsy.com/113154",
    "stallId": "113154",
    "status": "pending",
    "message": "已收到，等待管理员采集",
    "submittedAt": "2026-05-22T10:00:00Z"
  }
}
```

`status` 取值：`pending` | `collecting` | `approved` | `rejected`

## 2. 查询状态

`GET /api/v1/stall/status?clientId={uuid}`

响应 `data` 字段同提交接口。

## 3. 下载商品（仅 `approved`）

`GET /api/v1/products?clientId={uuid}`

响应示例：

```json
{
  "code": 0,
  "data": [
    { "code": "A1001", "price": 128.5 },
    { "货号": "B2002", "批价": 99 }
  ]
}
```

也支持 `{ "data": { "list": [ ... ] } }` 或 `{ "products": [ ... ] }`。

字段兼容：`code` / `货号`，`price` / `批价` / `批发价`。

## 管理员审核（App 内，手机号 `134291242148`）

1. 使用管理员手机号 **登录**（须先注册一次）
2. **我的 → 审核数据**
3. 填写 **网商园 Cookie**（浏览器登录 wsy.com 后 F12 复制）
4. 对待审记录点 **一键采集并审核通过**：按档口 URL 抓取货号+批价 → 上传 → 用户状态变为 `approved`
5. **我的 → 用户管理**：查看全部注册用户，可修改手机号/密码/昵称/clientId，或删除用户（管理员账号不可删）

接口（Header：`X-Admin-Phone`、`X-Client-Id`）：

- `GET /api/v1/app/admin/stalls?status=pending`
- `POST /api/v1/app/admin/products/upload` — body 同原管理上传
- `POST /api/v1/app/admin/stall/status` — 驳回等

登录/注册响应含 `isAdmin: true`（当 `phone` 为 `134291242148`）。该账号同时为商铺老板（`team.role=owner`）。

## 管理员采集（电脑端，可选）

使用仓库脚本（需管理员自行在浏览器登录网商园后配置 Cookie，**不在用户手机执行**）：

```powershell
# 1. 设置 Cookie（从浏览器 F12 复制，仅管理员电脑）
$env:WSY_COOKIE = "JSESSIONID=...; ..."

# 2. 采集档口 113154，输出 products.json
pwsh tool/admin_collect_wsy.ps1 -StallUrl "https://www.wsy.com/113154" -OutFile "products.json"

# 3. 上传到平台并审核用户（需平台提供管理接口或后台页面）
```

平台需实现：接收 `products.json`、关联 `clientId`、将状态改为 `approved`。
