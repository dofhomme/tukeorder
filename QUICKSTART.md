# 零安装快速上手指南

> **APK 只在 GitHub 云端打包。本地改代码后必须 `git push`，云端才会一致并生成新 APK。**
>
> 完整说明见 **[WORKFLOW.md](WORKFLOW.md)**。
>
> 你电脑上只需要：**Cursor + Git**（预览可选装 Flutter）。

---

## 总览：一图看懂

```
┌─────────────────┐    git push    ┌──────────────────┐
│  你电脑（Cursor）│ ──────────────▶│  GitHub 仓库      │
└─────────────────┘                └──────┬───────────┘
                                          │ 自动触发
                                          ▼
                                   ┌──────────────────┐
                                   │ GitHub Actions   │
                                   │ 云端编译 APK     │
                                   │（免费 / 6分钟）  │
                                   └──────┬───────────┘
                                          │ 上传
                                          ▼
                                   ┌──────────────────┐
                                   │ GitHub Release   │
                                   │ + Workflow产物   │
                                   └──────┬───────────┘
                                          │ 用手机浏览器下载
                                          ▼
                                   ┌──────────────────┐
                                   │ 你的 Android 手机│
                                   │ 直接点击安装 APK │
                                   └──────────────────┘
```

---

## 第一次：把项目推到 GitHub

### 1. 创建 GitHub 账号

如果还没有，去 <https://github.com> 注册。

### 2. 创建一个空仓库（不要勾"Initialize with README"）

仓库名可以叫 `tuke-kaidan-printer`，**Private**（私有）也行，反正是自己用。

### 3. 在 Cursor 终端执行（替换成你自己的仓库地址）

```powershell
cd D:\蓝海东\开单打印

# 初始化本地 git
git init
git add .
git commit -m "feat: 图可开单打印 V1.0.0 初版"
git branch -M main

# 关联远程仓库（替换 USER 和 REPO）
git remote add origin https://github.com/USER/REPO.git
git push -u origin main
```

> 如果 push 报"鉴权失败"，需要在 GitHub 上去 Settings → Developer settings → Personal access tokens，
> 生成一个 token，用它当密码登录。

### 4. 几秒钟后，GitHub Actions 自动开始构建

打开你的仓库页面 → 顶部 **Actions** 标签 → 能看到一个正在跑的任务"**构建 Android APK**"。

大约 **5–8 分钟** 后会变成绿色对勾 ✔。

### 5. 下载编译好的 APK

点进刚才的工作流详情页 → 滚到底部 → **Artifacts** 区域 → 点击 **`tukorder`** 下载 zip。

解压 zip → 里面就是 APK 文件。

### 6. 安装到 Android 手机

把 APK 文件传到手机（微信、QQ、网盘都行）→ 点击安装 → 系统会提示"未知来源应用"，去设置里允许一下 → 安装完成。

---

## 日常开发循环（改代码 → 推 GitHub → 下 APK）

### 改完代码后（必须推送，云端才一致）

```powershell
# 一键推送 + 自动打开 Actions 页面
pwsh tool/push_and_build.ps1 -Message "fix: 修复 XXX 问题"
```

或手动：`git add .` → `git commit -m "..."` → `git push origin main`

GitHub Actions 自动构建 → 约 5–8 分钟 → Actions 底部 **Artifacts → `tukorder`** → 解压 **`tukorder.apk`** 装手机。

> **不要在本机打正式 APK。** 本地只用 Chrome 预览看界面（`pwsh tool/preview_chrome.ps1`）。

### 升级版本号（建议每次发布前做）

```powershell
# 修一个 Bug → patch（1.0.0 → 1.0.1）
pwsh tool/bump_version.ps1 -Level patch -Notes "修复了开单数量计算错误"

git add .
git commit -m "chore: release V1.0.1"
git push

# 想直接发 Release（手机端可以从 Releases 页面直接下载）：
git tag v1.0.1
git push origin v1.0.1
```

推 tag 后 GitHub Actions 会自动：
1. 编译 APK
2. 在 GitHub 的 Releases 标签页创建一个新版本
3. 把 APK 挂在 Release 上供下载

你或员工只要打开 `https://github.com/USER/REPO/releases` 就能用手机直接下载最新版。

---

## 手动触发构建（不用推代码）

进入 GitHub → 仓库 → Actions → 左侧选择"构建 Android APK"工作流 → 右上角 **Run workflow** → 选 `release` 或 `debug` → 点绿色按钮。

5 分钟后下载 APK。

---

## 关于 APK 签名

GitHub Actions 默认用 **debug 签名** 打包，可以正常安装使用。但：

- 不能上架应用商店
- 重装时如果跟之前不同签名，系统会提示"应用与已有版本不一致"

如果以后要上架，需要在 GitHub Actions 里加上签名配置，参考：

```yaml
# .github/workflows/build-apk.yml 里增加
- name: 解码 keystore
  run: echo "${{ secrets.KEYSTORE_BASE64 }}" | base64 -d > android/app/key.jks

- name: 配置签名
  run: |
    echo "storeFile=key.jks" >> android/key.properties
    echo "storePassword=${{ secrets.STORE_PASSWORD }}" >> android/key.properties
    echo "keyAlias=${{ secrets.KEY_ALIAS }}" >> android/key.properties
    echo "keyPassword=${{ secrets.KEY_PASSWORD }}" >> android/key.properties
```

并在仓库 Settings → Secrets and variables → Actions 里配置好对应的 Secret。

详细签名配置见 `android/app/BUILD_GRADLE_REFERENCE.md`。

---

## 实在还是想本地预览？

已安装 Flutter 时，用固定端口启动 Chrome 预览：

**永久地址：`http://localhost:7357`**（端口 `7357` 写死在脚本里，不要改）

```powershell
pwsh tool/preview_chrome.ps1
```

改完代码在终端按 `r` 即可热重载，浏览器刷新同一地址即可。

如果还没装 Flutter，可参考 README.md 第 3.1 节安装 SDK（约 1GB，不需要 VS 2022）。

但**只测手机功能的话完全没必要**。你的目标是 Android 手机用，云端编译比本地编译省事多了：
- 不用占电脑空间（Flutter SDK 4GB+，Android Studio 5GB+）
- 不用每次自己跑命令
- 团队多人协作时所有人都用同一个云端环境，不会"我电脑上能跑你电脑上不行"

---

## FAQ

**Q：GitHub Actions 是免费的吗？**
A：对于公开仓库 100% 免费。私有仓库每月有 2000 分钟免费额度，一次构建约 6 分钟，**够你每月跑 300 多次**。

**Q：我没有海外网络，GitHub Actions 能用吗？**
A：能。Actions 是跑在 GitHub 自己的服务器上的，你只需要能 `git push`（用国内网络通常可以，慢一点而已）。如果连 push 都不行，可以考虑用 Gitee（码云）的 Gitee Go，配置类似。

**Q：手机怎么从 GitHub 下 APK？**
A：用手机浏览器登录 GitHub，到 Releases 页面，点 APK 链接即可。或者你下到电脑再发到微信/QQ 转到手机。

**Q：可以打包给老板手机直接装吗？**
A：可以。把 GitHub Release 的 APK 链接发给老板（如果仓库是 Private 需要给老板权限），或者你下载下来直接发给他。
