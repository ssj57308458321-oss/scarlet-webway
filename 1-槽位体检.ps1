# ============================================================
# 1-槽位体检.ps1  —— 秒级盘点游戏根目录（.NET 直接遍历 FileInfo，最快）
# 产出：清单 JSON（供后续脚本复用）+ CSV（人看）
# 用法： powershell -NoProfile -ExecutionPolicy Bypass -File 1-槽位体检.ps1
#        powershell ... -File 1-槽位体检.ps1 -Root "D:\cs复盘文件\真红合集"
# ============================================================
param(
    [string]$Root = "D:\cs复盘文件\真红合集",
    [string]$OutDir = "$PSScriptRoot\输出",
    [string[]]$IgnoreExe = @("python.exe","pythonw.exe","dxwebsetup.exe","unins000.exe","vcredist_x86.exe","vcredist_x64.exe","UnityCrashHandler64.exe","UnityCrashHandler32.exe")
)

$ErrorActionPreference = "Stop"
if (-not (Test-Path -LiteralPath $Root)) { throw "根目录不存在：$Root" }
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

$sw = [Diagnostics.Stopwatch]::StartNew()
$archExt = @(".7z", ".zip", ".rar", ".apk", ".gz", ".bz2")

# ---------- 1) 找槽位目录（名字形如 A5621），最多 3 层 ----------
$slots = New-Object System.Collections.Generic.List[string]
function Find-Slots([string]$path, [int]$depth) {
    if ($depth -gt 3) { return }
    foreach ($d in [System.IO.Directory]::EnumerateDirectories($path)) {
        if ($d -match '\\A\d{4}$') { $slots.Add($d); continue }
        Find-Slots $d ($depth + 1)
    }
}
Find-Slots $Root 1
Write-Host ("扫描到 {0} 个槽位目录（{1:n2}s）" -f $slots.Count, $sw.Elapsed.TotalSeconds)

# ---------- 2) 单次遍历统计：直接读 FileInfo，不再 new 对象 ----------
$results = foreach ($slot in $slots) {
    $name    = [System.IO.Path]::GetFileName($slot)
    $parent  = Split-Path $slot -Parent
    $batch   = [System.IO.Path]::GetFileName($parent)
    $files = 0; $size = 0L; $exes = $null; $innerArc = 0; $apk = 0L; $pending = 0
    try {
        $di = New-Object System.IO.DirectoryInfo $slot
        foreach ($fi in $di.EnumerateFiles("*", [System.IO.SearchOption]::AllDirectories)) {
            $files++
            $size += $fi.Length
            $ext = $fi.Extension.ToLower()
            if ($ext -eq ".exe") {
                if ($IgnoreExe.IndexOf($fi.Name.ToLower()) -lt 0) {
                    if ($null -eq $exes) { $exes = New-Object System.Collections.Generic.List[string] }
                    $exes.Add($fi.Name)
                }
            }
            elseif ($ext -eq ".apk") { $apk += $fi.Length }
            elseif ($archExt -contains $ext) { $innerArc++ }
            if ($fi.Name -like "*.downloading*" -or $fi.Name -like "*.bdtmp*") { $pending++ }
        }
    } catch { Write-Warning ("枚举失败 {0}：{1}" -f $slot, $_.Exception.Message) }

    # 根目录里残留的外层压缩包（真正“还没解压”的）
    $rootPkg = 0
    foreach ($f in [System.IO.Directory]::GetFiles($slot)) {
        $n = [System.IO.Path]::GetFileName($f)
        $e = [System.IO.Path]::GetExtension($f).ToLower()
        if ($e -eq ".apk") { continue }   # APK 是保留资产，不算待解压包
        if ($n -notlike "*.downloading*" -and (($archExt -contains $e) -or $n -like "*2408@PSD*")) { $rootPkg++ }
    }

    [pscustomobject]@{
        批次     = $batch
        槽位     = $name
        路径     = $slot
        文件数   = $files
        大小MB   = [math]::Round($size / 1MB, 1)
        主程序数 = if ($exes) { $exes.Count } else { 0 }
        主程序   = if ($exes) { ($exes | Select-Object -First 3) -join "," } else { "" }
        有本体   = [bool]($exes)
        根目录包 = $rootPkg
        包内压缩 = $innerArc
        未下完   = $pending
        APK大小MB = [math]::Round($apk / 1MB, 1)
    }
}

# ---------- 3) 落盘 ----------
$results = @($results)
if ($results.Count -eq 0) { Write-Warning "没扫到任何槽位，检查 -Root：$Root"; return }
$stamp = Get-Date -Format "yyyyMMdd-HHmm"
$json = Join-Path $OutDir "槽位清单_$stamp.json"
$csv  = Join-Path $OutDir "槽位清单_$stamp.csv"
$results | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $json -Encoding UTF8
$results | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
Copy-Item -LiteralPath $json -Destination (Join-Path $OutDir "槽位清单_最新.json") -Force
Copy-Item -LiteralPath $csv  -Destination (Join-Path $OutDir "槽位清单_最新.csv")  -Force
$sw.Stop()

# ---------- 4) 小结 ----------
$totalGB = [math]::Round((($results | Measure-Object 大小MB -Sum).Sum) / 1024, 2)
Write-Host ""
Write-Host ("{0} 个槽位 / {1} GB / {2:n0} 个文件 / 耗时 {3:n1}s" -f $results.Count, $totalGB, (($results | Measure-Object 文件数 -Sum).Sum), $sw.Elapsed.TotalSeconds)
$noBody = @($results | Where-Object { -not $_.有本体 })
Write-Host ("无本体：{0} 个" -f $noBody.Count)
if ($noBody.Count) { $noBody | Format-Table 批次, 槽位, 根目录包, APK大小MB -AutoSize | Out-String | Write-Host }
$needUnpack = @($results | Where-Object { $_.根目录包 -gt 0 })
Write-Host ("根目录还有压缩包：{0} 个" -f $needUnpack.Count)
if ($needUnpack.Count) { $needUnpack | Format-Table 批次, 槽位, 根目录包, 大小MB -AutoSize | Out-String | Write-Host }
Write-Host ("清单：{0}" -f $json)
