# ============================================================
# 2-批量解压.ps1  —— 两段式批量解压（验包 -> 解外层 -> 解内层 -> 压平 -> 校验 -> 重试1次）
# 并发 2（作业池），全量日志；不依赖 7-Zip，用已装 Bandizip 的 bz.exe
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File 2-批量解压.ps1 -WhatIfOnly
#   powershell ... -File 2-批量解压.ps1                      # 自动找所有根目录有压缩包的槽位
#   powershell ... -File 2-批量解压.ps1 -Slots "A5671,A5672" -RemoveArchive
# ============================================================
param(
    [string]$Root = "D:\cs复盘文件\真红合集",
    [string]$Bz = "D:\bandizip\bz.exe",
    [string]$Password = "GUOTAKU",
    [int]$MaxParallel = 3,
    [string]$Slots = "",                 # 逗号分隔；留空=自动找
    [switch]$RemoveArchive,              # 成功后源包移入回收站
    [switch]$WhatIfOnly,                 # 只列清单不动手
    [string]$OutDir = "$PSScriptRoot\输出",
    [string[]]$IgnoreExe = @("python.exe","pythonw.exe","dxwebsetup.exe","unins000.exe","vcredist_x86.exe","vcredist_x64.exe","UnityCrashHandler64.exe","UnityCrashHandler32.exe")
)

$ErrorActionPreference = "Stop"
if (-not (Test-Path -LiteralPath $Bz)) { throw "找不到 Bandizip 命令行：$Bz" }
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

$script:LogPath = Join-Path $OutDir ("解压日志_{0}.txt" -f (Get-Date -Format "yyyyMMdd-HHmmss"))
$script:BzPath  = $Bz
. (Join-Path $PSScriptRoot "lib-解压函数.ps1")

Write-Log "开始：Root=$Root  并发=$MaxParallel  移源包=$RemoveArchive"

# ---------- 找目标槽位（结构：根\批次\Axxxx~Ayyyy\Axxxx，最多 3 层）----------
$want = @($Slots -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$targets = New-Object System.Collections.Generic.List[string]
function Find-Slots2([string]$path, [int]$depth) {
    if ($depth -gt 3) { return }
    foreach ($d in [System.IO.Directory]::EnumerateDirectories($path)) {
        if ($d -match '\\A\d{4}$') { $targets.Add($d); continue }
        Find-Slots2 $d ($depth + 1)
    }
}
Find-Slots2 $Root 1
$targets = @($targets | Where-Object {
        # 父目录应形如 A5651~A5660（真实批次目录），避免把测试/资料目录里同名文件夹当成槽位
        ([System.IO.Path]::GetFileName([System.IO.Path]::GetDirectoryName($_)) -match '^A\d{4}') -and
        ($want.Count -eq 0 -or ($want -contains [System.IO.Path]::GetFileName($_))) -and
        (@(Get-SlotArchives $_).Count -gt 0)
    } | Select-Object -Unique)

$names = @($targets | ForEach-Object { [System.IO.Path]::GetFileName($_) })
Write-Log ("待处理槽位 {0} 个：{1}" -f $names.Count, ($names -join ","))
if ($names.Count -eq 0) { Write-Log "没有需要解压的槽位"; return }
if ($WhatIfOnly) { Write-Log "仅体检模式，未做任何改动"; return }

# ---------- 作业池（并发上限 MaxParallel）----------
$queue = New-Object System.Collections.Queue
$targets | ForEach-Object { $queue.Enqueue($_) }
$running = @{}
$results = @()
$libPath = Join-Path $PSScriptRoot "lib-解压函数.ps1"

while ($queue.Count -gt 0 -or $running.Count -gt 0) {
    while ($running.Count -lt $MaxParallel -and $queue.Count -gt 0) {
        $slot = $queue.Dequeue()
        $job = Start-Job -ScriptBlock {
            param($libPath, $slotPath, $pwdText, $bzPath, $logPath, $ignoreCsv, $rm)
            $script:LogPath = $logPath
            $script:BzPath  = $bzPath
            $Password       = $pwdText
            $ignore         = @($ignoreCsv -split ',')
            . $libPath
            Invoke-OneSlot -slotPath $slotPath -ignore $ignore -removeArchive ([bool]$rm)
        } -ArgumentList $libPath, $slot, $Password, $Bz, $script:LogPath, ($IgnoreExe -join ','), [bool]$RemoveArchive
        $running[$job.Id] = @{ Job = $job; Slot = $slot }
        Write-Log ("开始：" + [System.IO.Path]::GetFileName($slot))
    }
    Start-Sleep -Seconds 3
    foreach ($id in ($running.Keys | Sort-Object)) {
        $job = $running[$id].Job
        if ($job.State -in @("Completed", "Failed", "Stopped")) {
            $r = Receive-Job $job -ErrorAction SilentlyContinue
            if ($r) {
                $results += $r
                Write-Log ("结束：{0} -> {1}（{2}s）" -f $r.槽位, $r.结果, $r.秒)
                if ($r.备注) { Add-Content -LiteralPath $script:LogPath -Value ("    " + $r.备注) -Encoding UTF8 -ErrorAction SilentlyContinue }
            } else {
                Write-Log ("作业无返回：" + [System.IO.Path]::GetFileName($running[$id].Slot))
                $results += [pscustomobject]@{ 槽位 = [System.IO.Path]::GetFileName($running[$id].Slot); 结果 = "作业异常"; 秒 = 0; 备注 = "" }
            }
            Remove-Job $job -Force
            $running.Remove($id)
            Write-Log ("##P## {0}/{1}" -f $results.Count, $names.Count)
        }
    }
}

# ---------- 汇总 ----------
Write-Log ""
Write-Log "===== 汇总 ====="
foreach ($g in ($results | Group-Object 结果)) {
    Write-Log ("{0}：{1} 个 -> {2}" -f $g.Name, $g.Count, (($g.Group | ForEach-Object { $_.槽位 }) -join ","))
}
$csv = Join-Path $OutDir ("解压结果_{0}.csv" -f (Get-Date -Format "yyyyMMdd-HHmmss"))
$results | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
Write-Log ("明细：{0}  日志：{1}" -f $csv, $script:LogPath)
