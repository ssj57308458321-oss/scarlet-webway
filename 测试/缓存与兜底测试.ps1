# 真红网道 · 本轮新逻辑可重复测试：检索缓存 + 超时中断 + 错误落盘
# 用法：powershell -NoProfile -File 测试\缓存与兜底测试.ps1
# 退出码：0=全部通过，1=有失败；加 -KeepTemp 保留临时目录便于排查

param([switch]$KeepTemp)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms

# --- 定位主脚本（本脚本在 整理脚本\测试\ 下）---
$mainPs1 = Join-Path $PSScriptRoot '..\图形界面.ps1'
$mainPs1 = [IO.Path]::GetFullPath($mainPs1)
if (-not (Test-Path -LiteralPath $mainPs1)) {
    Write-Host "找不到主脚本: $mainPs1" -ForegroundColor Red
    exit 1
}

# --- 隔离临时目录（不污染真实输出）---
$testDir = Join-Path $env:TEMP ('zh_test_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $testDir -Force | Out-Null
$script:OutDir = $testDir
$script:QueryCacheDir = Join-Path $testDir '查询缓存'
$script:QueryCacheTtlSec = 6 * 3600

# --- 解释器三档探测（对齐主脚本：venv -> 内嵌 -> PATH python）---
$pyRoot = Split-Path -Parent (Split-Path -Parent $mainPs1)
$venvPy = Join-Path $pyRoot '工具\venv\Scripts\python.exe'
if (Test-Path -LiteralPath $venvPy) {
    $script:PyExe = $venvPy
} else {
    $embPy = Join-Path $pyRoot '工具\python\python.exe'
    if (Test-Path -LiteralPath $embPy) { $script:PyExe = $embPy } else { $script:PyExe = 'python' }
}
Write-Host ("解释器: " + $script:PyExe)

# --- 从主脚本 AST 抽取被测函数真身，定义到当前 runspace（测的是真身，不是副本）---
$tokens = $null; $parseErr = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($mainPs1, [ref]$tokens, [ref]$parseErr)
if ($parseErr.Count -gt 0) {
    Write-Host '主脚本解析失败:' -ForegroundColor Red
    $parseErr | ForEach-Object { $_.Message }
    exit 1
}
$want = @('Get-CacheFingerprint', 'Get-QueryCache', 'Set-QueryCache', 'Write-PyCallLog',
          'Invoke-PythonProcess', 'Invoke-PatchPy', 'Escape-CmdArg')
$fns = $ast.FindAll({ param($a)
    if ($a -is [System.Management.Automation.Language.FunctionDefinitionAst]) {
        $n = $a.Name -replace '^script:', ''
        $want -contains $n
    }
}, $true)
foreach ($fn in $fns) { Invoke-Expression $fn.Extent.Text }
$got = $fns.Name | ForEach-Object { $_ -replace '^script:', '' }
foreach ($w in $want) {
    if ($got -notcontains $w) { Write-Host "未抽到函数: $w" -ForegroundColor Red; exit 1 }
}

# --- 轻量断言 ---
$script:pass = 0; $script:fail = 0
function Record($name, $ok, $detail = '') {
    if ($ok) { $script:pass++; Write-Host "[PASS] $name" -ForegroundColor Green }
    else { $script:fail++; Write-Host "[FAIL] $name  $detail" -ForegroundColor Red }
}

# ===== A. 指纹 =====
$fp1 = Get-CacheFingerprint @('search', 'True', 'rpg', 'hot', 'False', 'vn', '夏日')
$fp2 = Get-CacheFingerprint @('search', 'True', 'rpg', 'hot', 'False', 'vn', '夏日')
$fp3 = Get-CacheFingerprint @('search', 'True', 'rpg', 'new', 'False', 'vn', '夏日')
Record 'A1 同参数指纹一致' ($fp1 -eq $fp2) "$fp1 / $fp2"
Record 'A2 不同参数指纹不同' ($fp1 -ne $fp3) "$fp1 / $fp3"
Record 'A3 指纹为12位十六进制' ($fp1 -match '^[0-9a-f]{12}$') $fp1

# ===== B. 缓存读写 =====
Record 'B1 空目录未命中返回null' ($null -eq (Get-QueryCache 'nope12345678'))

$fakeTsv = Join-Path $testDir 'fake_result.tsv'
"site`trel`ttitle" | Out-File -LiteralPath $fakeTsv -Encoding UTF8
Set-QueryCache $fp1 $fakeTsv
$hit = Get-QueryCache $fp1
Record 'B2 写后命中返回tsv路径' ($hit -eq $fakeTsv) "[$hit]"

# 过期：把时间戳改成 10 小时前
$jf = Join-Path $script:QueryCacheDir ($fp1 + '.json')
$old = @{ ts = [int][DateTimeOffset]::Now.ToUnixTimeSeconds() - 36000; tsv = $fakeTsv }
$old | ConvertTo-Json | Out-File -LiteralPath $jf -Encoding UTF8
Record 'B3 过期返回null' ($null -eq (Get-QueryCache $fp1))

# 结果文件丢失
Set-QueryCache $fp2 $fakeTsv
Remove-Item -LiteralPath $fakeTsv -Force
Record 'B4 结果文件丢失返回null' ($null -eq (Get-QueryCache $fp2))

# json 损坏：不应抛异常，返回 null
Set-QueryCache $fp3 $fakeTsv
'{{{not json' | Out-File -LiteralPath (Join-Path $script:QueryCacheDir ($fp3 + '.json')) -Encoding UTF8
$threw = $false
try { $null = Get-QueryCache $fp3 } catch { $threw = $true }
Record 'B5 损坏json返回null且不抛异常' (-not $threw)

# ===== C. 正常进程调用 =====
$cOut = Invoke-PatchPy @('-c', 'print("zh_test_ok")')
Record 'C1 正常命令返回stdout' ($cOut -match 'zh_test_ok') "[$($cOut.Trim())]"

# ===== D. 超时中断 + 错误落盘 =====
$logDir = Join-Path $testDir '后端错误日志'
$before = @(Get-ChildItem -LiteralPath $logDir -ErrorAction SilentlyContinue)
$dOut = Invoke-PythonProcess @('-c', 'import time;time.sleep(3)') -TimeoutMs 1500
Record 'D1 超时返回中断文案' ($dOut -match '超时') "[$($dOut.Trim())]"
Start-Sleep -Milliseconds 200
$logs = @(Get-ChildItem -LiteralPath $logDir -ErrorAction SilentlyContinue)
Record 'D2 超时已落盘错误日志' ($logs.Count -ge 1) "日志数=$($logs.Count)"
if ($logs.Count -ge 1) {
    $content = Get-Content -LiteralPath $logs[0].FullName -Raw -Encoding UTF8
    Record 'D3 日志含超时中断标记' ($content -match '超时中断: True')
}

# 退出码非 0 落盘并记录退出码
$null = Invoke-PythonProcess @('-c', 'import sys;sys.exit(3)')
Start-Sleep -Milliseconds 200
$logs2 = @(Get-ChildItem -LiteralPath $logDir -ErrorAction SilentlyContinue)
$exitLog = $logs2 | Select-Object -Last 1
$exitOk = $false
if ($exitLog) {
    $ec = Get-Content -LiteralPath $exitLog.FullName -Raw -Encoding UTF8
    $exitOk = $ec -match '退出码: 3'
}
Record 'D4 非零退出码写日志并记退出码' $exitOk

# --- 汇总 ---
Write-Host ''
Write-Host ("==== 结果: PASS {0} / FAIL {1} ====" -f $script:pass, $script:fail)
if (-not $KeepTemp) {
    Remove-Item -LiteralPath $testDir -Recurse -Force -ErrorAction SilentlyContinue
} else {
    Write-Host "临时目录保留: $testDir"
}
exit $(if ($script:fail -gt 0) { 1 } else { 0 })
