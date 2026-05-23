<#
.SYNOPSIS
    管理员：将 products.json 上传到平台（货号自动去重）

.PARAMETER ApiBase
    平台地址，如 https://api.你的域名.com

.PARAMETER AdminToken
    server/.env 中的 ADMIN_TOKEN

.PARAMETER ClientId
    用户 App 里显示的「本机编号」

.PARAMETER ProductsFile
    admin_collect_wsy.ps1 生成的 JSON

.EXAMPLE
    pwsh tool/admin_upload_to_server.ps1 `
      -ApiBase "https://api.example.com" `
      -AdminToken "xxx" `
      -ClientId "用户uuid" `
      -ProductsFile "products.json"
#>

param(
    [Parameter(Mandatory = $true)][string]$ApiBase,
    [Parameter(Mandatory = $true)][string]$AdminToken,
    [Parameter(Mandatory = $true)][string]$ClientId,
    [Parameter(Mandatory = $true)][string]$ProductsFile
)

$ErrorActionPreference = 'Stop'
$base = $ApiBase.TrimEnd('/')
$products = Get-Content $ProductsFile -Raw -Encoding UTF8 | ConvertFrom-Json
$body = @{
    clientId = $ClientId
    products = @($products)
} | ConvertTo-Json -Depth 5

$headers = @{
    Authorization = "Bearer $AdminToken"
    'Content-Type' = 'application/json'
}

$r = Invoke-RestMethod -Uri "$base/api/v1/admin/products/upload" `
    -Method Post -Headers $headers -Body $body
Write-Host ($r | ConvertTo-Json -Depth 5)
