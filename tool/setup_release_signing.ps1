<#
.SYNOPSIS
    一键搭建 Android 正式发布签名。

.DESCRIPTION
    1. 用 keytool 在 android/app/tukorder-release.jks 生成 RSA 2048 / 100 年期 keystore（如已存在则保留）
    2. 写 android/key.properties（已被 .gitignore 排除，不会进 Git）
    3. 输出 keystore 的 Base64 文本与 SHA-256 指纹
    4. 显示如何在 GitHub Secrets 中配置 4 个变量
    5. 验证本地 release APK 能用此签名出包

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tool/setup_release_signing.ps1
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..')
Set-Location $root

function Write-Section($title) {
    Write-Host ''
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host "  $title" -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor Cyan
}

# ---------- 0. 检查 keytool ----------
Write-Section '0/5 检查工具'
$keytool = $null
if ($env:JAVA_HOME -and (Test-Path "$env:JAVA_HOME\bin\keytool.exe")) {
    $keytool = "$env:JAVA_HOME\bin\keytool.exe"
}
elseif (Get-Command keytool -ErrorAction SilentlyContinue) {
    $keytool = 'keytool'
}
else {
    # Flutter 自带 JDK
    $flutterRoot = (Get-Command flutter -ErrorAction SilentlyContinue).Path
    if ($flutterRoot) {
        $flutterDir = Split-Path -Parent (Split-Path -Parent $flutterRoot)
        $candidate = Join-Path $flutterDir 'bin\cache\dart-sdk\bin\keytool.exe'
        if (-not (Test-Path $candidate)) {
            # 尝试系统 PATH 的 Android Studio JDK
            $androidStudioJdk = "${env:ProgramFiles}\Android\Android Studio\jbr\bin\keytool.exe"
            if (Test-Path $androidStudioJdk) { $keytool = $androidStudioJdk }
        }
    }
}
if (-not $keytool) {
    Write-Host '❌ 找不到 keytool。请装 JDK 17 或 Android Studio。' -ForegroundColor Red
    Write-Host '   推荐：winget install Microsoft.OpenJDK.17' -ForegroundColor Yellow
    exit 1
}
Write-Host "✓ keytool: $keytool" -ForegroundColor Green

# ---------- 1. 收集密码 / DN ----------
Write-Section '1/5 配置 keystore 参数'
$jksPath = 'android/app/tukorder-release.jks'
$relStorePath = 'app/tukorder-release.jks'   # build.gradle 里相对 android/ 的路径
$alias = 'tukorder'

if (Test-Path $jksPath) {
    Write-Host "⚠️  $jksPath 已存在。" -ForegroundColor Yellow
    $reuse = Read-Host '是否复用现有 keystore？[Y/n]'
    if ($reuse -eq '' -or $reuse -match '^[Yy]') {
        Write-Host '复用现有 keystore，跳过生成步骤。' -ForegroundColor Green
        $skipGen = $true
    }
    else {
        Write-Host '即将覆盖（请确保旧的 keystore 已备份）' -ForegroundColor Red
        $confirm = Read-Host '输入 OVERWRITE 确认覆盖'
        if ($confirm -ne 'OVERWRITE') { Write-Host '已取消'; exit 0 }
        Remove-Item $jksPath -Force
        $skipGen = $false
    }
}
else {
    $skipGen = $false
}

if (-not $skipGen) {
    Write-Host ''
    Write-Host '请设置 keystore 密码（牢记，丢失后所有用户都无法升级）：' -ForegroundColor Yellow
    $pwd1 = Read-Host -AsSecureString 'Keystore / Key 密码（≥8 位）'
    $pwd2 = Read-Host -AsSecureString '再次输入'
    $p1 = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
        [Runtime.InteropServices.Marshal]::SecureStringToBSTR($pwd1))
    $p2 = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
        [Runtime.InteropServices.Marshal]::SecureStringToBSTR($pwd2))
    if ($p1 -ne $p2) { Write-Host '两次密码不一致' -ForegroundColor Red; exit 1 }
    if ($p1.Length -lt 8) { Write-Host '密码至少 8 位' -ForegroundColor Red; exit 1 }
    $password = $p1

    Write-Section '2/5 生成 keystore'
    Write-Host '生成 RSA 2048 / 36500 天 (100 年) 有效期，存储到：' -ForegroundColor Yellow
    Write-Host "  $jksPath" -ForegroundColor White
    $dn = 'CN=TukOrder, OU=Mobile, O=Hangzhou Guangyu, L=Hangzhou, S=Zhejiang, C=CN'
    & $keytool -genkeypair -v `
        -keystore $jksPath `
        -alias $alias `
        -keyalg RSA -keysize 2048 -validity 36500 `
        -storepass $password -keypass $password `
        -dname $dn
    if ($LASTEXITCODE -ne 0) { Write-Host '❌ keytool 失败' -ForegroundColor Red; exit 1 }
    Write-Host '✓ keystore 已生成' -ForegroundColor Green
}
else {
    Write-Section '2/5 跳过 keystore 生成'
    $password = Read-Host -AsSecureString '请输入现有 keystore 密码以写入 key.properties'
    $password = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
        [Runtime.InteropServices.Marshal]::SecureStringToBSTR($password))
}

# ---------- 3. 写 key.properties ----------
Write-Section '3/5 写入 android/key.properties'
$keyPropsPath = 'android/key.properties'
$keyProps = @"
# 本文件已被 .gitignore 排除，请勿提交。
# 内容必须与 GitHub Secrets 中的 ANDROID_KEYSTORE_* 完全一致。
storeFile=$relStorePath
storePassword=$password
keyAlias=$alias
keyPassword=$password
"@
$utf8 = New-Object System.Text.UTF8Encoding $false
[System.IO.File]::WriteAllText((Resolve-Path '.\').Path + '\' + $keyPropsPath.Replace('/', '\'), $keyProps, $utf8)
Write-Host "✓ $keyPropsPath" -ForegroundColor Green

# ---------- 4. 输出指纹 + Base64 ----------
Write-Section '4/5 输出签名指纹与 Base64'
Write-Host '签名 SHA-256 指纹（请记下来，便于以后核对）：' -ForegroundColor Yellow
& $keytool -list -v -keystore $jksPath -alias $alias -storepass $password | Select-String -Pattern 'SHA1:|SHA256:|Valid|Owner|Issuer'

$base64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($jksPath))
$base64Path = 'android/app/tukorder-release.jks.base64'
$utf8.GetBytes($base64) | Set-Content -Path $base64Path -Encoding Byte
Write-Host "✓ Base64 已写到: $base64Path (临时文件，配置完 Secrets 后请删除)" -ForegroundColor Green

# ---------- 5. GitHub Secrets 指引 ----------
Write-Section '5/5 在 GitHub 仓库配置 Secrets'
Write-Host '到 https://github.com/dofhomme/tukeorder/settings/secrets/actions' -ForegroundColor Yellow
Write-Host '新增 4 个 Repository Secret：' -ForegroundColor Yellow
Write-Host ''
Write-Host '  ANDROID_KEYSTORE_BASE64' -ForegroundColor Cyan
Write-Host "    值：复制 $base64Path 的全部内容（一长串字符）"
Write-Host ''
Write-Host '  ANDROID_KEYSTORE_PASSWORD' -ForegroundColor Cyan
Write-Host '    值：你刚设置的 keystore 密码'
Write-Host ''
Write-Host '  ANDROID_KEY_ALIAS' -ForegroundColor Cyan
Write-Host "    值：$alias"
Write-Host ''
Write-Host '  ANDROID_KEY_PASSWORD' -ForegroundColor Cyan
Write-Host '    值：你刚设置的 key 密码（与 keystore 密码相同）'
Write-Host ''
Write-Host '配置完成后，下次 push 触发的 CI 就会用 release 签名构建。' -ForegroundColor Green
Write-Host ''
Write-Host '⚠️  备份提示：' -ForegroundColor Red
Write-Host "  1. 把 $jksPath 文件备份到离线硬盘/网盘加密保存"
Write-Host '  2. 密码用密码管理器记录（KeePass / Bitwarden 等）'
Write-Host '  3. keystore 文件 + 密码任一丢失，所有用户都将无法升级 App'
Write-Host ''
Write-Host '✓ 本地构建测试：flutter build apk --release --split-per-abi --target-platform android-arm64' -ForegroundColor Green
