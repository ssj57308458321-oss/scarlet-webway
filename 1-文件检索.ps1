# ============================================================
# 1-文件检索.ps1 —— 体检 + 解压预演 合并版（只读，不动任何文件）
#   1) 调 1-槽位体检.ps1：统计槽位 / 体积 / 文件数 / 主程序 / 无本体 / 待解包
#   2) 读回 槽位清单_最新.json，列出"根目录还有压缩包"的槽位
#   3) 调 2-批量解压.ps1 -WhatIfOnly：列出每个待解压包叫什么、多大、解到哪
#   最后打印一行合并结论，便于一眼判断"要不要接着解压"
# 用法： powershell -NoProfile -ExecutionPolicy Bypass -File 1-文件检索.ps1
#        powershell ... -File 1-文件检索.ps1 -Root "D:\cs复盘文件\真红合集"
# ============================================================
param(
    [string]$Root = "D:\cs复盘文件\真红合集",
    [string]$OutDir = "$PSScriptRoot\输出"
)

$ErrorActionPreference = "Stop"
if (-not (Test-Path -LiteralPath $Root)) { throw "根目录不存在：$Root" }
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

$swAll = [Diagnostics.Stopwatch]::StartNew()
$psExe = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
if (-not (Test-Path -LiteralPath $psExe)) { $psExe = "powershell.exe" }

Write-Host ""
Write-Host "========== 第 1 步 / 共 3 步：盘点目录（只读） ==========" -ForegroundColor Cyan
& $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot '1-槽位体检.ps1') -Root $Root -OutDir $OutDir
$code1 = $LASTEXITCODE
if ($code1 -ne 0) { Write-Host "体检失败，退出码 $code1" -ForegroundColor Red; exit $code1 }

$jsonPath = Join-Path $OutDir "槽位清单_最新.json"
if (-not (Test-Path -LiteralPath $jsonPath)) { Write-Host "找不到清单：$jsonPath" -ForegroundColor Red; exit 2 }
$rows = @(Get-Content -LiteralPath $jsonPath -Raw -Encoding UTF8 | ConvertFrom-Json)

Write-Host ""
Write-Host "========== 第 2 步 / 共 3 步：筛出还需要解压的槽位 ==========" -ForegroundColor Cyan
$needUnpack = @($rows | Where-Object { $_.根目录包 -gt 0 })
$noBody = @($rows | Where-Object { -not $_.有本体 })
$pending = @($rows | Where-Object { $_.未下完 -gt 0 })
$apkSlots = @($rows | Where-Object { $_.APK大小MB -gt 0 })

if ($needUnpack.Count -eq 0) {
    Write-Host "  所有槽位根目录都没有待解压的压缩包 —— 可以直接去「启动测试」。" -ForegroundColor Green
}
else {
    $needUnpack | Sort-Object 批次, 槽位 |
        Select-Object 批次, 槽位, 根目录包, @{ n = '包内再套包'; e = { $_.包内压缩 } }, APK大小MB |
        Format-Table -AutoSize | Out-String -Width 160 | Write-Host
}

Write-Host ""
Write-Host "========== 第 3 步 / 共 3 步：解压预演（只列包，不解压） ==========" -ForegroundColor Cyan
$code3 = 0
if ($needUnpack.Count -gt 0) {
    & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot '2-批量解压.ps1') -Root $Root -OutDir $OutDir -WhatIfOnly
    $code3 = $LASTEXITCODE
    if ($code3 -ne 0) { Write-Host "解压预演失败，退出码 $code3" -ForegroundColor Red }
}
else { Write-Host "  跳过：没有待解压的包。" -ForegroundColor Green }

$swAll.Stop()
$totalGB = [math]::Round((($rows | Measure-Object 大小MB -Sum).Sum) / 1024, 2)
$pkgSum = ($needUnpack | Measure-Object 根目录包 -Sum).Sum
Write-Host ""
Write-Host "===== 检索结论 =====" -ForegroundColor Yellow
Write-Host ("槽位 {0} 个 / {1} GB / {2:n0} 个文件 / 用掉 {3:n1} 秒" -f $rows.Count, $totalGB, (($rows | Measure-Object 文件数 -Sum).Sum), $swAll.Elapsed.TotalSeconds)
Write-Host ("无本体（只有 APK 或空壳）：{0} 个{1}" -f $noBody.Count, $(if ($noBody.Count) { " -> " + (($noBody | ForEach-Object { $_.槽位 }) -join ',') } else { '' }))
Write-Host ("待解压：{0} 个槽位 / {1} 个压缩包{2}" -f $needUnpack.Count, [int]$pkgSum, $(if ($needUnpack.Count) { " -> 下一步点「启动解压」" } else { " -> 无需解压" }))
Write-Host ("下载未完成（有临时文件）：{0} 个{1}" -f $pending.Count, $(if ($pending.Count) { " -> " + (($pending | ForEach-Object { $_.槽位 }) -join ',') } else { '' }))
Write-Host ("带 APK 的槽位：{0} 个（APK 一律保留，不解压、不清理）" -f $apkSlots.Count)
Write-Host ("清单：{0}" -f $jsonPath)
Write-Host ""
exit 0
