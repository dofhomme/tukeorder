<#
.SYNOPSIS
    【仅管理员电脑】在已登录网商园的前提下，采集档口货号+批价，导出 JSON

.DESCRIPTION
    用户手机 App 不执行此脚本。管理员在浏览器登录 www.wsy.com 后，
    从 F12 复制 Cookie 到环境变量 WSY_COOKIE，再运行本脚本。

.PARAMETER StallUrl
    档口链接，如 https://www.wsy.com/113154

.PARAMETER OutFile
    输出 JSON 路径

.EXAMPLE
    $env:WSY_COOKIE = "JSESSIONID=...; ..."
    pwsh tool/admin_collect_wsy.ps1 -StallUrl "https://www.wsy.com/113154" -OutFile "products.json"
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$StallUrl,

    [string]$OutFile = "products.json"
)

$ErrorActionPreference = 'Stop'

if (-not $env:WSY_COOKIE) {
    Write-Host '请设置环境变量 WSY_COOKIE（浏览器登录网商园后从 F12 复制 Cookie）' -ForegroundColor Red
    exit 1
}

$headers = @{
    'User-Agent' = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/120.0.0.0 Safari/537.36'
    'Cookie'     = $env:WSY_COOKIE
    'Accept'     = 'application/json, text/html, */*'
    'Referer'    = $StallUrl
}

$uri = [Uri]$StallUrl
$origin = "$($uri.Scheme)://$($uri.Host)"
$stallId = ($uri.AbsolutePath -replace '^/|\.htm$' -split '/') | Where-Object { $_ -match '^\d+$' } | Select-Object -First 1

Write-Host "采集档口: $StallUrl (id=$stallId)" -ForegroundColor Cyan

$html = (Invoke-WebRequest -Uri $StallUrl -Headers $headers -UseBasicParsing).Content
if ($html -match '欢迎登录|TPL_username') {
    Write-Host 'Cookie 无效或已过期，请重新登录网商园' -ForegroundColor Red
    exit 1
}

# 简易解析：货号 + 批价（与 App 端 wsy_product_parser 规则类似）
$products = [System.Collections.Generic.List[object]]::new()
$pairRe = [regex]'货号\s*[：:]\s*([^<\s]+)[\s\S]{0,800}?批价\s*[：:]\s*([\d.]+)'
foreach ($m in $pairRe.Matches($html)) {
    $code = $m.Groups[1].Value.Trim()
    $price = [double]$m.Groups[2].Value
    if ($code) { $products.Add([ordered]@{ code = $code; price = $price }) }
}

# 尝试分页接口
if ($stallId) {
    $apis = @(
        "/ajax/shop/goodsList.htm?shop_id=$stallId&page={0}&rows=100",
        "/ajax/shop/goodsList.htm?shopId=$stallId&page={0}&rows=100"
    )
    foreach ($api in $apis) {
        for ($page = 1; $page -le 50; $page++) {
            $u = "$origin$($api -f $page)"
            try {
                $body = (Invoke-WebRequest -Uri $u -Headers $headers -UseBasicParsing -TimeoutSec 15).Content
                if ($body -match '货号|goods_no|批价') {
                    foreach ($m in $pairRe.Matches($body)) {
                        $code = $m.Groups[1].Value.Trim()
                        $price = [double]$m.Groups[2].Value
                        if ($code) { $products.Add([ordered]@{ code = $code; price = $price }) }
                    }
                    $jsonRe = [regex]'"货号"\s*:\s*"([^"]+)"[\s\S]{0,400}?"批价"\s*:\s*"?([\d.]+)"?'
                    foreach ($m in $jsonRe.Matches($body)) {
                        $products.Add([ordered]@{ code = $m.Groups[1].Value; price = [double]$m.Groups[2].Value })
                    }
                }
            } catch { break }
        }
    }
}

$unique = @{}
foreach ($p in $products) {
    if (-not $unique.ContainsKey($p.code)) { $unique[$p.code] = $p }
}
$list = $unique.Values | ForEach-Object { @{ code = $_.code; price = $_.price } }

if ($list.Count -eq 0) {
    Write-Host '未解析到商品，请检查档口页 HTML 或联系开发补充解析规则' -ForegroundColor Yellow
    exit 2
}

$list | ConvertTo-Json -Depth 5 | Set-Content -Path $OutFile -Encoding UTF8
Write-Host "已导出 $($list.Count) 条 -> $OutFile" -ForegroundColor Green
Write-Host '请上传到平台后台，并将对应 clientId 用户审核为 approved' -ForegroundColor Yellow
