# ============================================================
# 3-启动测试.ps1  —— 批量"能不能跑"：并发启动 → 崩溃即时判定 → 存活看窗口 → 干净收尾
# 判定：正常 / 正常(启动器模式) / 可疑(无窗口) / 可疑(退出码0) / 崩溃 / 无PC版 / 启动失败
# 用法：
#   powershell ... -File 3-启动测试.ps1 -WhatIfOnly                 # 只挑主程序，不启动
#   powershell ... -File 3-启动测试.ps1                             # 全量，默认并发 3
#   powershell ... -File 3-启动测试.ps1 -Slots "A5538,A5533" -Parallel 2
#   powershell ... -File 3-启动测试.ps1 -KeepRunning                # 测完不关（留着玩）
#   powershell ... -File 3-启动测试.ps1 -Retries 0                  # 不重试（默认 2：崩了自动再开一次，因为 RenPy 在本机随机崩）
# ============================================================
param(
    [string]$Root = "D:\cs复盘文件\真红合集",
    [string]$ListJson = "",
    [string]$Slots = "",
    [int]$WaitSeconds = 15,
    [int]$Parallel = 3,
    [string[]]$IgnoreExe = @("python.exe", "pythonw.exe", "dxwebsetup.exe", "unins000.exe", "vcredist_x86.exe", "vcredist_x64.exe", "UnityCrashHandler64.exe", "UnityCrashHandler32.exe"),
    [switch]$KeepRunning,
    [switch]$ShowWindow,
    [int]$Retries = 2,
    [switch]$WhatIfOnly,
    [string]$OutDir = "$PSScriptRoot\输出"
)

$ErrorActionPreference = "Stop"
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$stamp = Get-Date -Format "yyyyMMdd-HHmm"
$csvOut = Join-Path $OutDir "启动测试_$stamp.csv"
$logTxt = Join-Path $OutDir "启动测试_$stamp.txt"

function W([string]$m) {
    $line = "[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $m
    try { Add-Content -LiteralPath $logTxt -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue } catch { }
    Write-Host $m
}

# ---- 安全结束进程树：用 .NET 起 taskkill 并吞掉 stderr，绝不抛错 ----
function Kill-Tree([int]$procId) {
    if ($procId -le 0) { return }
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = "taskkill"
        $psi.Arguments = "/F /T /PID $procId"
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $q = [System.Diagnostics.Process]::Start($psi)
        $q.StandardOutput.ReadToEnd() | Out-Null
        $q.StandardError.ReadToEnd() | Out-Null
        $q.WaitForExit(10000) | Out-Null
    } catch { }
}

# ---- 兜底清理：按槽位路径扫一遍，清掉 Job 里没清干净的进程 ----
function Stop-SlotProcs([string]$slotPath, [int]$procId) {
    Kill-Tree $procId
    Start-Sleep -Milliseconds 400
    for ($k = 0; $k -lt 3; $k++) {
        $sweep = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.ExecutablePath -and $_.ExecutablePath.StartsWith($slotPath, "OrdinalIgnoreCase") })
        if ($sweep.Count -eq 0) { break }
        foreach ($q in $sweep) { Kill-Tree ([int]$q.ProcessId) }
        Start-Sleep -Milliseconds 500
    }
}

# ---------- 取清单 ----------
if ($ListJson -and (Test-Path -LiteralPath $ListJson)) { $rows = Get-Content -LiteralPath $ListJson -Raw -Encoding UTF8 | ConvertFrom-Json }
elseif (Test-Path -LiteralPath (Join-Path $OutDir "槽位清单_最新.json")) { $rows = Get-Content -LiteralPath (Join-Path $OutDir "槽位清单_最新.json") -Raw -Encoding UTF8 | ConvertFrom-Json }
else { throw "缺少槽位清单，请先跑 1-槽位体检.ps1" }

$rows = @($rows)
$want = @($Slots -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
if ($want.Count -gt 0) { $rows = @($rows | Where-Object { $want -contains $_.槽位 }) }
$rows = @($rows | Where-Object { $_.有本体 })
W ("待测槽位：{0} 个，并发 {1}，每槽最长观察 {2}s" -f $rows.Count, $Parallel, $WaitSeconds)
if ($rows.Count -eq 0) { return }

# ---------- 挑主程序：层级最浅 -> 不是 32 位小号 -> 体积最大 ----------
function Get-MainExe([string]$slot, [string[]]$ignore) {
    $ig = @()
    foreach ($x in $ignore) { if ($x) { $ig += $x.ToLower() } }
    $cands = @()
    $di = New-Object System.IO.DirectoryInfo $slot
    foreach ($fi in $di.EnumerateFiles("*", [System.IO.SearchOption]::AllDirectories)) {
        if ($fi.Extension.ToLower() -ne ".exe") { continue }
        if ($ig -contains $fi.Name.ToLower()) { continue }
        if ($fi.DirectoryName -match '\\lib\\(\w+-)?(windows|linux|mac)') { continue }
        $depth = ($fi.FullName.Substring($slot.Length).Split('\')).Count - 1
        # 名字里带 -32 / _32 / x86 / 32bit 的是 32 位或旧版启动器，本机实测容易崩，排到后面
        $w32 = if ($fi.BaseName -match '(-32|_32|x86|32bit|i386)$') { 1 } else { 0 }
        $cands += [pscustomobject]@{ Path = $fi.FullName; Dir = $fi.DirectoryName; Name = $fi.Name; Depth = $depth; W32 = $w32; Size = $fi.Length }
    }
    if ($cands.Count -eq 0) { return $null }
    $preferred = @($cands | Where-Object { $_.W32 -eq 0 })
    if ($preferred.Count -eq 0) { $preferred = $cands }
    return ($preferred | Sort-Object Depth, @{ Expression = "Size"; Descending = $true } | Select-Object -First 1)
}

# ---------- 单槽测试（独立 Job 里跑）----------
$worker = {
    param($slotName, $slotPath, $mainPath, $mainName, $mainDir, $waitSec, $keep, $noShow)
    $keep = (("$keep" -replace '^\[bool\]','') -eq 'True')
    $noShow = (("$noShow" -replace '^\[bool\]','') -eq 'True')

    $killer = {
        param([int]$id)
        if ($id -le 0) { return }
        try {
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = "taskkill"
            $psi.Arguments = "/F /T /PID $id"
            $psi.UseShellExecute = $false
            $psi.CreateNoWindow = $true
            $psi.RedirectStandardOutput = $true
            $psi.RedirectStandardError = $true
            $q = [System.Diagnostics.Process]::Start($psi)
            $q.StandardOutput.ReadToEnd() | Out-Null
            $q.StandardError.ReadToEnd() | Out-Null
            $q.WaitForExit(10000) | Out-Null
        } catch { }
    }

    $before = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($slotPath, "OrdinalIgnoreCase") } | ForEach-Object { $_.Id })
    $sw = [Diagnostics.Stopwatch]::StartNew()
    # 直接用 Win32 CreateProcess 启动（UseShellExecute=false），避免 ShellExecute 对中文/括号/波浪号路径解析失败
    $startGame = {
        param($exePath, $workDir)
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $exePath
        $psi.WorkingDirectory = $workDir
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        # 把游戏的 stdout/stderr 接到自己管的管道并异步读完丢弃：既不让它的文字污染作业输出，也不会因缓冲区满而卡住
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $proc = [System.Diagnostics.Process]::Start($psi)
        try { $proc.BeginOutputReadLine(); $proc.BeginErrorReadLine() } catch { }
        return $proc
    }
    try { $p = & $startGame $mainPath $mainDir }
    catch {
        Start-Sleep -Milliseconds 1200
        try { $p = & $startGame $mainPath $mainDir }
        catch { return [pscustomobject]@{ 槽位 = $slotName; 主程序 = $mainName; 结果 = "启动失败"; 退出码 = ""; 秒 = 0; 备注 = ($_.Exception.Message + "（重试1次仍失败；文件存在=" + (Test-Path -LiteralPath $mainPath) + "）"); 进程 = 0 } }
    }

    # 不打扰模式：最小化 + 若抢了前台就把焦点还回去
    if ($noShow) {
        $winCode = @"
using System;
using System.Runtime.InteropServices;
public class GameWin {
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
}
"@
        try { Add-Type -TypeDefinition $winCode } catch { }
        $prevFg = [GameWin]::GetForegroundWindow()
        $tame = {
            param($proc)
            try {
                $proc.Refresh()
                $h = $proc.MainWindowHandle
                if ($h -ne [IntPtr]::Zero) {
                    [GameWin]::ShowWindow($h, 0) | Out-Null                                            # SW_HIDE：窗口完全隐藏，看不见也抢不到焦点
                    if ([GameWin]::GetForegroundWindow() -eq $h -and $prevFg -ne [IntPtr]::Zero) {
                        [GameWin]::SetForegroundWindow($prevFg) | Out-Null
                    }
                }
            } catch { }
        }
    }

    while ($sw.Elapsed.TotalSeconds -lt $waitSec) {
        try { $p.Refresh() } catch { }
        if ($p.HasExited) { break }
        if ($noShow) {
            & $tame $p
            if ($sw.Elapsed.TotalSeconds -lt 6) { Start-Sleep -Milliseconds 50 }   # 刚启动那几秒高频盯防，50ms 内压回去
            else { Start-Sleep -Milliseconds 200 }
        }
        else { Start-Sleep -Milliseconds 500 }
    }
    try { $p.Refresh() } catch { }
    $alive = -not $p.HasExited
    $code = if ($p.HasExited) { $p.ExitCode } else { "" }
    $title = ""
    if ($alive) { try { $title = $p.MainWindowTitle } catch { } }

    $children = @()
    if (-not $alive) {
        $children = @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
                $_.Path -and $_.Path.StartsWith($slotPath, "OrdinalIgnoreCase") -and ($before -notcontains $_.Id)
            } | Select-Object Id, Name)
    }

    if ($alive -and $noShow) { $verdict = "正常"; $note = "进程存活（窗口已隐藏，未打扰桌面）" }
    elseif ($alive -and $title) { $verdict = "正常"; $note = "窗口：" + $title }
    elseif ($alive) { $verdict = "可疑(无窗口)"; $note = "进程存活 ${waitSec}s 但没有主窗口" }
    elseif ($children.Count -gt 0) { $verdict = "正常(启动器模式)"; $note = "父进程退出，子进程存活：" + (($children | ForEach-Object { $_.Name } | Select-Object -First 2) -join ",") }
    elseif ($code -eq 0) { $verdict = "可疑(退出码0)"; $note = "正常退出但无留存进程" }
    else { $verdict = "崩溃"; $note = ("退出码 {0} (0x{1:X8})" -f $code, [uint32]([int64]$code -band 0xFFFFFFFF)) }

    if (-not $keep) {
        & $killer $p.Id
        Start-Sleep -Milliseconds 600
        for ($k = 0; $k -lt 4; $k++) {
            $sweep = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.ExecutablePath -and $_.ExecutablePath.StartsWith($slotPath, "OrdinalIgnoreCase") })
            if ($sweep.Count -eq 0) { break }
            foreach ($q in $sweep) { & $killer ([int]$q.ProcessId) }
            Start-Sleep -Milliseconds 600
        }
        $left = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.ExecutablePath -and $_.ExecutablePath.StartsWith($slotPath, "OrdinalIgnoreCase") }).Count
        return [pscustomobject]@{ 槽位 = $slotName; 主程序 = $mainName; 结果 = $verdict; 退出码 = $code; 秒 = [math]::Round($sw.Elapsed.TotalSeconds, 1); 备注 = $note; 进程 = $p.Id; 残留 = $left }
    }
    return [pscustomobject]@{ 槽位 = $slotName; 主程序 = $mainName; 结果 = $verdict; 退出码 = $code; 秒 = [math]::Round($sw.Elapsed.TotalSeconds, 1); 备注 = $note; 进程 = $p.Id }
}

# ---------- 预挑主程序 ----------
$tasks = @()
foreach ($row in $rows) {
    $main = Get-MainExe $row.路径 $IgnoreExe
    $tasks += [pscustomobject]@{ Row = $row; Main = $main }
}

if ($WhatIfOnly) {
    $manifest = @()
    foreach ($t in $tasks) {
        if ($t.Main) {
            W ("{0}: {1}  ({2} MB)" -f $t.Row.槽位, $t.Main.Path, [math]::Round($t.Main.Size / 1MB, 1))
            $manifest += [pscustomobject]@{
                '槽位'   = $t.Row.槽位
                '槽位路径' = $t.Row.路径
                '主程序'  = $t.Main.Path
                '目录'   = $t.Main.Dir
                '大小MB' = [math]::Round($t.Main.Size / 1MB, 1)
            }
        }
        else { W ("{0}: 无可用 exe" -f $t.Row.槽位) }
    }
    # 给「游戏列表」用：把挑好的主程序落成清单，双击就能直接开
    if ($manifest.Count -gt 0) {
        $mf = Join-Path $OutDir '主程序清单_最新.json'
        $manifest | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $mf -Encoding UTF8
        W ("主程序清单：{0}（{1} 条）" -f $mf, $manifest.Count)
    }
    W "仅体检模式，未启动任何程序"
    return
}

# ---------- 作业池 ----------
$queue = New-Object System.Collections.Queue
$results = @()
foreach ($t in $tasks) {
    if ($t.Main) { $queue.Enqueue($t) }
    else {
        W ("{0}: 无可用 exe（可能只有 APK）" -f $t.Row.槽位)
        $results += [pscustomobject]@{ 槽位 = $t.Row.槽位; 主程序 = ""; 结果 = "无PC版"; 退出码 = ""; 秒 = 0; 备注 = "只有 APK 或压缩"; 进程 = 0 }
    }
}

$running = @{}
$attempts = @{}
$noShowMode = -not $ShowWindow
$swAll = [Diagnostics.Stopwatch]::StartNew()
while ($queue.Count -gt 0 -or $running.Count -gt 0) {
    while ($running.Count -lt $Parallel -and $queue.Count -gt 0) {
        $t = $queue.Dequeue()
        $job = Start-ThreadJob -ScriptBlock $worker -ArgumentList $t.Row.槽位, $t.Row.路径, $t.Main.Path, $t.Main.Name, $t.Main.Dir, $WaitSeconds, [bool]$KeepRunning, [bool]$noShowMode
        $attempts[$t.Row.槽位] = 1 + $(if ($attempts.ContainsKey($t.Row.槽位)) { [int]$attempts[$t.Row.槽位] } else { 0 })
        $running[$job.Id] = @{ Job = $job; Slot = $t.Row.槽位; SlotPath = $t.Row.路径; Task = $t; Attempt = $attempts[$t.Row.槽位] }
        W ("开始：" + $t.Row.槽位 + " -> " + $t.Main.Name + $(if ($attempts[$t.Row.槽位] -gt 1) { "（第 $($attempts[$t.Row.槽位]) 次尝试）" } else { "" }))
    }
    Start-Sleep -Milliseconds 800
    foreach ($id in @($running.Keys)) {
        if (-not $running.ContainsKey($id)) { continue }
        $job = $running[$id].Job
        if ($job.State -notin @("Completed", "Failed", "Stopped")) { continue }
        try {
            $raw = @(Receive-Job $job -ErrorAction SilentlyContinue)
            $r = @($raw | Where-Object { $_ -and $_.PSObject.Properties['槽位'] })
            if ($r.Count -gt 0) {
                $one = $r[0]
                $curAttempt = [int]$running[$id].Attempt
                if ($one.结果 -eq '崩溃' -and $curAttempt -le $Retries) {
                    # 崩溃可通过重试排除（Ren'Py 这类包在这台机器上会随机崩，重试一次就有机会起来）
                    W ("   {0} -> 崩溃（第 {1} 次），自动重试" -f $one.槽位, $curAttempt)
                    $queue.Enqueue($running[$id].Task)
                    try { Stop-SlotProcs $running[$id].SlotPath ([int]$one.进程) } catch { }
                }
                else {
                    if ($Retries -gt 0 -and $curAttempt -gt 1) {
                        $one | Add-Member -NotePropertyName 尝试 -NotePropertyValue $curAttempt -Force
                        $one.备注 = $one.备注 + "（第${curAttempt}次尝试）"
                    }
                    $results += $one
                    W ("   {0} -> {1}  {2}（{3}s）" -f $one.槽位, $one.结果, $one.备注, $one.秒)
                    if (-not $KeepRunning) { Stop-SlotProcs $running[$id].SlotPath ([int]$one.进程) }
                }
            }
            else {
                $why = ""
                try { $why = $job.ChildJobs[0].JobStateInfo.Reason.Exception.Message } catch { }
                $errTxt = ""
                try { $errTxt = (($job.ChildJobs[0].Error | ForEach-Object { $_.ToString() }) -join " || ") } catch { }
                $rawTxt = (($raw | ForEach-Object { $_.ToString() }) -join " | ")
                W ("作业无返回：" + $running[$id].Slot + "  原因：" + $why + "  错误流：" + $errTxt + "  原始输出：" + $rawTxt)
                $results += [pscustomobject]@{ 槽位 = $running[$id].Slot; 主程序 = ""; 结果 = "作业异常"; 退出码 = ""; 秒 = 0; 备注 = $why; 进程 = 0 }
                try { Stop-SlotProcs $running[$id].SlotPath 0 } catch { }
            }
        } catch {
            W ("   单槽处理异常（继续）：" + $_.Exception.Message)
            $results += [pscustomobject]@{ 槽位 = $running[$id].Slot; 主程序 = ""; 结果 = "作业异常"; 退出码 = ""; 秒 = 0; 备注 = $_.Exception.Message; 进程 = 0 }
        }
        try { Remove-Job $job -Force } catch { }
        $running.Remove($id)
        W ("##P## {0}/{1}" -f $results.Count, $tasks.Count)
    }
}

$results | Export-Csv -LiteralPath $csvOut -NoTypeInformation -Encoding UTF8
W ""
W ("===== 汇总（总耗时 {0:n1} 分钟）=====" -f $swAll.Elapsed.TotalMinutes)
foreach ($g in ($results | Group-Object 结果 | Sort-Object Count -Descending)) {
    W ("{0}：{1} 个 -> {2}" -f $g.Name, $g.Count, (($g.Group | ForEach-Object { $_.槽位 }) -join ","))
}
W ("明细：{0}" -f $csvOut)
