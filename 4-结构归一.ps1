# ============================================================
# 4-结构归一.ps1 —— 下载/拷贝来的文件结构归一化（跑体检前先跑它）
# 处理两类问题：
#   1) 区间目录名里的 '~' 被网盘客户端转码成 '¬'（U+00AC），改回来
#   2) 槽位多套了一层同名目录（A5558\A5558\包），把文件提上来并删空壳
# 用法： powershell -ExecutionPolicy Bypass -File 4-结构归一.ps1 [-Root "..."] [-DryRun]
# ============================================================
param(
    [string]$Root = "D:\cs复盘文件\真红合集",
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"
if (-not (Test-Path -LiteralPath $Root)) { throw "根目录不存在：$Root" }

$sw = [Diagnostics.Stopwatch]::StartNew()
$renamed = 0
$flattened = 0
$slots = 0
$problems = New-Object System.Collections.Generic.List[string]

# ---------- 1) 修正区间目录名 '¬' -> '~' ----------
foreach ($date in [System.IO.Directory]::EnumerateDirectories($Root)) {
    $dateName = [System.IO.Path]::GetFileName($date)
    if ($dateName -notmatch '^\d{4}\.\d{1,2}\.\d{1,2}$') { continue }
    foreach ($range in [System.IO.Directory]::EnumerateDirectories($date)) {
        $leaf = [System.IO.Path]::GetFileName($range)
        if ($leaf -notmatch 'A\d{4}[\u00AC\uFF5E]A\d{4}') { continue }
        $fixed = $leaf -replace '[\u00AC\uFF5E]', '~'
        $target = Join-Path $date $fixed
        if (Test-Path -LiteralPath $target) { $problems.Add("目标已存在，跳过改名：$target"); continue }
        if ($DryRun) { Write-Host "  [预演] 改名 $leaf -> $fixed" }
        else {
            Rename-Item -LiteralPath $range -NewName $fixed
            Write-Host "  改名 $leaf -> $fixed"
        }
        $renamed++
    }
}

# ---------- 2) 压平「槽位里又套同名目录」 ----------
foreach ($date in [System.IO.Directory]::EnumerateDirectories($Root)) {
    foreach ($range in [System.IO.Directory]::EnumerateDirectories($date)) {
        foreach ($slot in [System.IO.Directory]::EnumerateDirectories($range)) {
            $slotLeaf = [System.IO.Path]::GetFileName($slot)
            if ($slotLeaf -notmatch '^A\d{4}$') { continue }
            $slots++
            $inner = Join-Path $slot $slotLeaf
            if (-not (Test-Path -LiteralPath $inner)) { continue }
            if ([System.IO.Directory]::EnumerateFileSystemEntries($slot).Count -gt 1) {
                $problems.Add("槽位里既有文件又有同名子目录，未处理：$slot")
                continue
            }
            $files = @([System.IO.Directory]::EnumerateFiles($inner))
            if ($files.Count -eq 0) {
                $problems.Add("空同名子目录，未动：$slot（去体检看看是否需要手工处理）")
                continue
            }
            if ($DryRun) {
                Write-Host ("  [预演] 压平 {0}（内含 {1} 个文件）" -f $slotLeaf, $files.Count)
            }
            else {
                foreach ($f in $files) {
                    $dest = Join-Path $slot ([System.IO.Path]::GetFileName($f))
                    Move-Item -LiteralPath $f -Destination $dest -Force
                }
                $left = @([System.IO.Directory]::EnumerateFileSystemEntries($inner))
                if ($left.Count -eq 0) { [System.IO.Directory]::Delete($inner, $true) }
                Write-Host ("  压平 {0}（{1} 个文件）" -f $slotLeaf, $files.Count)
            }
            $flattened++
        }
    }
}

$sw.Stop()
Write-Host ""
Write-Host ("扫描槽位 {0} 个；改名 {1} 个；压平 {2} 个；耗时 {3:N1}s" -f $slots, $renamed, $flattened, $sw.Elapsed.TotalSeconds)
if ($problems.Count -gt 0) {
    Write-Host "需要人看的问题：" -ForegroundColor Yellow
    $problems | ForEach-Object { Write-Host "  - $_" }
}
if ($DryRun) { Write-Host "（预演模式，未做任何修改）" -ForegroundColor Cyan }
