<#
.SYNOPSIS
    一次性把所有 ScaffoldMessenger.showSnackBar(SnackBar(content: Text(...))) 替换为 AppToast.info(context, ...)

.DESCRIPTION
    匹配两种常见模式：
    1. cascade:
       ScaffoldMessenger.of(context)
         ..hideCurrentSnackBar()
         ..showSnackBar(SnackBar(content: Text(MSG)));
    2. 单/多行调用：
       ScaffoldMessenger.of(context).showSnackBar(
         (const)? SnackBar(content: Text(MSG)),
       );

    替换后自动给文件加 `import '../utils/app_toast.dart';`（如尚未存在）。
    复杂 SnackBar（带 duration、action、Row 等）跳过，需要手动处理。
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$root = Resolve-Path (Join-Path $PSScriptRoot '..')
$libRoot = Join-Path $root 'lib'

# 跳过工具自身和 utils 目录的实现文件
$skip = @(
    'app_toast.dart',
    'app_messenger.dart',
    'migrate_snackbar_to_toast.ps1'
)

$files = Get-ChildItem -Path $libRoot -Recurse -Filter *.dart |
    Where-Object { $skip -notcontains $_.Name }

$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
$replaced = 0
$touchedFiles = New-Object System.Collections.Generic.List[string]

foreach ($f in $files) {
    $original = [System.IO.File]::ReadAllText($f.FullName, [System.Text.UTF8Encoding]::new($false))
    $content = $original

    # Pattern 1: cascade (multi-line)
    # ScaffoldMessenger.of(context)
    #   ..hideCurrentSnackBar()
    #   ..showSnackBar(SnackBar(content: Text(MSG)));
    $content = [System.Text.RegularExpressions.Regex]::Replace(
        $content,
        '(?s)ScaffoldMessenger\.of\((context|ctx)\)\s*\.\.hideCurrentSnackBar\(\)\s*\.\.showSnackBar\(SnackBar\(content:\s*Text\((.+?)\)\)\)\s*;',
        'AppToast.info($1, $2);'
    )

    # Pattern 2: single inline call
    # ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(MSG)));
    $content = [System.Text.RegularExpressions.Regex]::Replace(
        $content,
        'ScaffoldMessenger\.of\((context|ctx)\)\.showSnackBar\(\s*(?:const\s+)?SnackBar\(content:\s*Text\((.+?)\)\)\s*,?\s*\)\s*;',
        'AppToast.info($1, $2);'
    )

    # Pattern 3: multi-line ScaffoldMessenger.of(context).showSnackBar(
    #              (const)? SnackBar(content: Text(MSG)),
    #            );
    $content = [System.Text.RegularExpressions.Regex]::Replace(
        $content,
        '(?s)ScaffoldMessenger\.of\((context|ctx)\)\.showSnackBar\(\s*(?:const\s+)?SnackBar\(\s*content:\s*Text\((.+?)\)\s*,?\s*\)\s*,?\s*\)\s*;',
        'AppToast.info($1, $2);'
    )

    if ($content -ne $original) {
        # 如果文件被修改，确保 import app_toast.dart 存在
        if ($content -notmatch "import\s+'[^']*app_toast\.dart'" -and
            $content -notmatch 'import\s+"[^"]*app_toast\.dart"') {
            # 计算正确的相对路径
            $relPath = $f.FullName.Substring($libRoot.Length + 1) -replace '\\', '/'
            $depth = ($relPath -split '/').Length - 1   # 不含文件名的目录深度
            $prefix = '../' * $depth
            if ($depth -eq 0) { $prefix = '' }
            $importLine = "import '${prefix}utils/app_toast.dart';"

            # 找到最后一条 import 语句插入
            $lines = $content -split "`r?`n"
            $lastImportIdx = -1
            for ($i = 0; $i -lt $lines.Length; $i++) {
                if ($lines[$i] -match '^import\s+') {
                    $lastImportIdx = $i
                }
            }
            if ($lastImportIdx -ge 0) {
                $before = $lines[0..$lastImportIdx] -join "`n"
                $after  = ''
                if ($lastImportIdx + 1 -lt $lines.Length) {
                    $after = $lines[($lastImportIdx + 1)..($lines.Length - 1)] -join "`n"
                }
                $content = $before + "`n" + $importLine + "`n" + $after
            } else {
                $content = $importLine + "`n" + $content
            }
        }

        [System.IO.File]::WriteAllText($f.FullName, $content, $utf8NoBom)
        $touchedFiles.Add($f.FullName.Substring($root.Path.Length + 1))
        $replaced++
    }
}

Write-Host ""
Write-Host "Replaced $replaced files." -ForegroundColor Green
foreach ($t in $touchedFiles) {
    Write-Host "  - $t"
}

Write-Host ""
Write-Host "Remaining (manual) showSnackBar calls:" -ForegroundColor Yellow
$remaining = Select-String -Path "$libRoot\**\*.dart" -Pattern 'showSnackBar' -SimpleMatch -ErrorAction SilentlyContinue |
    Where-Object { $_.Path -notmatch '(app_toast|app_messenger)\.dart$' }
foreach ($r in $remaining) {
    $rel = $r.Path.Substring($root.Path.Length + 1)
    $line = $r.Line.Trim()
    Write-Host "  - ${rel} : line $($r.LineNumber)  ${line}"
}
