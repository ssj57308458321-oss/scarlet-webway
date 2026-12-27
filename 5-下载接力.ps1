# ============================================================
# 5-下载接力.ps1  —— 盯下载 → 下完自动归一 → 自动解压 → 自动体检
# 解决"人守着点下载、下完再手点三个按钮"的流程问题
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File 5-下载接力.ps1 -Once        # 只看当前下载状态
#   powershell ... -File 5-下载接力.ps1                                            # 盯到下完(静默120s)自动干活
#   powershell ... -File 5-下载接力.ps1 -StableSeconds 60 -MaxWaitMinutes 240
#   powershell ... -File 5-下载接力.ps1 -NoUnpack                                  # 只归一,不解压
# ============================================================
param(
    [string]$Root = "D:\cs复盘文件\真红合集",
    [int]$StableSeconds = 120,          # 目录连续多少秒无变化才算"下完"
    [int]$MaxWaitMinutes = 0,           # 0 = 一直等
    [int]$MaxParallel = 3,
    [switch]$NoUnpack,
    [switch]$Once,                      # 只检测一次，不等待不干活
    [string]$OutDir = "$PSScriptRoot\输出"
)

$ErrorActionPreference = "Stop"
if (-not (Test-Path -LiteralPath $Root)) { throw "根目录不存在：$Root" }
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$script:LogPath = Join-Path $OutDir ("下载接力_{0}.log" -f (Get-Date -Format "yyyyMMdd-HHmmss"))

function W([string]$m) {
    $line = "[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $m
    Add-Content -LiteralPath $script:LogPath -Value $line -Encoding UTF8
    Write-Host $m
}

# 网盘客户端未完成的临时文件：*.downloading / *.bdtmp / *.tmp
function Get-Pending {
    $di = New-Object System.IO.DirectoryInfo $Root
    $hit = @()
    foreach ($fi in $di.EnumerateFiles("*", [System.IO.SearchOption]::AllDirectories)) {
        if ($fi.Name -like "*.downloading*" -or $fi.Name -like "*.bdtmp*" -or $fi.Name -like "*.baiduyun*") {
            $hit += [pscustomobject]@{ 文件 = $fi.FullName.Replace($Root, ""); 大小MB = [math]::Round($fi.Length / 1MB, 1) }
        }
    }
    return $hit
}

function Get-Marker {
    $di = New-Object System.IO.DirectoryInfo $Root
    $cnt = 0; $last = [datetime]"2000-01-01"
    foreach ($fi in $di.EnumerateFiles("*", [System.IO.SearchOption]::AllDirectories)) {
        $cnt++
        if ($fi.LastWriteTime -gt $last) { $last = $fi.LastWriteTime }
    }
    return [pscustomobject]@{ 文件数 = $cnt; 最后变化 = $last }
}

W "开始：Root=$Root 静默阈值=${StableSeconds}s"

$pending = Get-Pending
W ("当前未完成临时文件：{0} 个" -f $pending.Count)
if ($pending.Count -gt 0) { $pending | Select-Object -First 20 | Format-Table -AutoSize | Out-String | Write-Host }

if ($Once) {
    $m = Get-Marker
    W ("快照：文件 {0} 个，最后变化 {1}" -f $m.文件数, $m.最后变化)
    W "仅检测模式，退出"
    return
}

$sw = [Diagnostics.Stopwatch]::StartNew()
$stableFrom = $null
$lastMarker = (Get-Marker)
while ($true) {
    Start-Sleep -Seconds 20
    $m = Get-Marker
    $p = Get-Pending
    if ($p.Count -gt 0) {
        $stableFrom = $null
        W ("下载中…… 残留临时文件 {0} 个，已等 {1:n0} 分钟" -f $p.Count, $sw.Elapsed.TotalMinutes)
    }
    elseif ($m.最后变化 -ne $lastMarker.最后变化 -or $m.文件数 -ne $lastMarker.文件数) {
        $stableFrom = Get-Date
        W ("有新文件落地：{0} 个，重新计时静默 {1}s" -f $m.文件数, $StableSeconds)
    }
    else {
        if ($null -eq $stableFrom) { $stableFrom = Get-Date }
        $idle = ((Get-Date) - $stableFrom).TotalSeconds
        if ($idle -ge $StableSeconds) { W ("已静默 {0:n0}s，判定下载完成" -f $idle); break }
        W ("等待静默 {0:n0}/{1}s" -f $idle, $StableSeconds)
    }
    $lastMarker = $m
    if ($MaxWaitMinutes -gt 0 -and $sw.Elapsed.TotalMinutes -ge $MaxWaitMinutes) { W "超过最长等待，转为立即处理"; break }
}

# ---------- 下完：归一 → 解压 → 体检 ----------
$norm = Join-Path $PSScriptRoot "4-结构归一.ps1"
W "① 结构归一"
& powershell -NoProfile -ExecutionPolicy Bypass -File $norm -Root $Root 2>&1 | ForEach-Object { W ("  " + $_) }

if (-not $NoUnpack) {
    $pack = Join-Path $PSScriptRoot "2-批量解压.ps1"
    W ("② 批量解压（并发 {0}，成功后移源包）" -f $MaxParallel)
    & powershell -NoProfile -ExecutionPolicy Bypass -File $pack -Root $Root -MaxParallel $MaxParallel -RemoveArchive 2>&1 | ForEach-Object { W ("  " + $_) }
}

$inv = Join-Path $PSScriptRoot "1-槽位体检.ps1"
W "③ 槽位体检"
& powershell -NoProfile -ExecutionPolicy Bypass -File $inv -Root $Root 2>&1 | ForEach-Object { W ("  " + $_) }

W ("全流程结束，用时 {0:n1} 分钟。日志：{1}" -f $sw.Elapsed.TotalMinutes, $script:LogPath)
