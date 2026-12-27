# ============================================================
# lib-解压函数.ps1  —— 2-批量解压.ps1 用的函数库（主程序与作业都会 dot-source 它）
# 依赖：Bandizip 命令行 bz.exe（D:\bandizip\bz.exe），密码默认 GUOTAKU
# ============================================================

# ---- 统一日志（写文件 + 控制台）----
function Write-Log([string]$msg) {
    $line = "[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $msg
    try { Add-Content -LiteralPath $script:LogPath -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue } catch { }
    Write-Host $line
}

# ---- 槽位根目录里的压缩包（外层包只会在根目录）----
function Get-SlotArchives([string]$slotPath) {
    $out = @()
    foreach ($f in [System.IO.Directory]::GetFiles($slotPath)) {
        $leaf = [System.IO.Path]::GetFileName($f)
        $ext  = [System.IO.Path]::GetExtension($f).ToLower()
        if ($leaf -like "*.downloading*" -or $leaf -like "*.bdtmp*" -or $leaf -like "*.baiduyun*") { continue }
        if ($leaf -like "*2408@PSD*" -or @(".7z", ".zip", ".rar") -contains $ext) { $out += $f }
    }
    return $out
}

# ---- 移入回收站（保留可恢复）----
function Move-ToRecycle([string]$path) {
    try {
        Add-Type -AssemblyName Microsoft.VisualBasic
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($path, 'OnlyErrorDialogs', 'SendToRecycleBin')
        return $true
    } catch { Write-Log "  移入回收站失败：$path -> $($_.Exception.Message)"; return $false }
}

# ---- 调用 bz.exe，带超时；返回 @{Code; Out} ----
function Invoke-Bz([string[]]$argList, [int]$timeoutSec = 1800) {
    $quoted = @()
    foreach ($a in $argList) {
        if ($a -match '[\s"]') { $quoted += '"' + ($a -replace '"', '\"') + '"' } else { $quoted += $a }
    }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:BzPath
    $psi.Arguments = ($quoted -join ' ')
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $so = $p.StandardOutput.ReadToEndAsync()
    $se = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($timeoutSec * 1000)) {
        try { $p.Kill() } catch { }
        return @{ Code = -9; Out = "TIMEOUT(${timeoutSec}s)" }
    }
    $txt = "$($so.Result)$($se.Result)"
    return @{ Code = $p.ExitCode; Out = $txt }
}

# ---- 找游戏本体 exe（排除运行库/安装器/崩溃处理器/lib 内辅助程序）----
function Get-GameExes([string]$slotPath, [string[]]$ignore) {
    $ig = @()
    foreach ($x in $ignore) { if ($x) { $ig += $x.ToLower() } }
    $arr = @()
    $di = New-Object System.IO.DirectoryInfo $slotPath
    foreach ($fi in $di.EnumerateFiles("*", [System.IO.SearchOption]::AllDirectories)) {
        if ($fi.Extension.ToLower() -ne ".exe") { continue }
        if ($ig -contains $fi.Name.ToLower()) { continue }
        if ($fi.DirectoryName -match '\\lib\\(\w+-)?(windows|linux|mac)') { continue }
        $arr += $fi.Name
    }
    return $arr
}

# ---- 递归压平：把 $src 的内容并入 $dest（遇到与 $dest 同名的子目录继续下钻）----
function Merge-Up([string]$src, [string]$dest) {
    if (-not (Test-Path -LiteralPath $src)) { return }
    foreach ($f in [System.IO.Directory]::GetFiles($src)) {
        $target = Join-Path $dest ([System.IO.Path]::GetFileName($f))
        try { Move-Item -LiteralPath $f -Destination $target -Force } catch { Write-Log ("  文件搬运失败 {0}：{1}" -f $f, $_.Exception.Message) }
    }
    $leafDest = [System.IO.Path]::GetFileName($dest)
    foreach ($d in [System.IO.Directory]::GetDirectories($src)) {
        if ([System.IO.Path]::GetFileName($d) -eq $leafDest) {
            Merge-Up $d $dest
        } else {
            $target = Join-Path $dest ([System.IO.Path]::GetFileName($d))
            if (Test-Path -LiteralPath $target) { Merge-Up $d $target }
            else { try { Move-Item -LiteralPath $d -Destination $target -Force } catch { Write-Log ("  目录搬运失败 {0}：{1}" -f $d, $_.Exception.Message) } }
        }
    }
    if (@([System.IO.Directory]::EnumerateFileSystemEntries($src)).Count -eq 0) {
        try { [System.IO.Directory]::Delete($src, $true) } catch { }
    }
}

# ---- 处理一个槽位：改名 -> 验包 -> 外层解压 -> 内层解压 -> 压平 -> 校验 ----
function Invoke-OneSlot([string]$slotPath, [string[]]$ignore, [bool]$removeArchive) {
    $name = [System.IO.Path]::GetFileName($slotPath)
    $t0 = Get-Date
    $notes = New-Object System.Collections.Generic.List[string]
    $archives = @(Get-SlotArchives $slotPath)
    if ($archives.Count -eq 0) {
        return [pscustomobject]@{ 槽位 = $name; 结果 = "跳过(无压缩包)"; 秒 = 0; 备注 = "" }
    }
    $exes = @(Get-GameExes $slotPath $ignore)
    $hasPSD = @($archives | Where-Object { $_ -like "*2408@PSD*" }).Count -gt 0
    if ($exes.Count -gt 0 -and -not $hasPSD) {
        return [pscustomobject]@{ 槽位 = $name; 结果 = "跳过(已有本体)"; 秒 = 0; 备注 = "" }
    }

    foreach ($arc in $archives) {
        $done = $false
        for ($try = 1; $try -le 2 -and -not $done; $try++) {
            $notes.Add("[$name 第${try}次]")
            $work = $arc
            if ($work -like "*2408@PSD*") {
                $newName = [regex]::Replace($work, '2408@PSD.*$', '7z')
                if (-not (Test-Path -LiteralPath $newName)) {
                    Move-Item -LiteralPath $work -Destination $newName -Force
                    $notes.Add("  改名 -> " + [System.IO.Path]::GetFileName($newName))
                }
                $work = $newName
            }
            $t = Invoke-Bz @("t", "-p:$Password", $work) 600
            if ($t.Code -ne 0) { $notes.Add("  验包失败 code=$($t.Code)"); continue }
            $notes.Add("  验包 OK")
            $t = Invoke-Bz @("x", "-p:$Password", "-o:$slotPath", "-y", "-target:auto", $work) 3600
            if ($t.Code -ne 0) { $notes.Add("  外层解压失败 code=$($t.Code)"); continue }
            $notes.Add("  外层解压 OK")
            $inner = @()
            $di = New-Object System.IO.DirectoryInfo $slotPath
            foreach ($fi in $di.EnumerateFiles("*", [System.IO.SearchOption]::AllDirectories)) {
                if ($fi.Extension.ToLower() -eq ".7z" -and $fi.FullName -ne $work) { $inner += $fi.FullName }
            }
            foreach ($in in $inner) {
                $dir = [System.IO.Path]::GetDirectoryName($in)
                $t = Invoke-Bz @("x", "-p:$Password", "-o:$dir", "-y", "-target:auto", $in) 3600
                if ($t.Code -ne 0) { $notes.Add("  内层解压失败 code=$($t.Code)"); continue }
                $notes.Add("  内层解压 OK：" + [System.IO.Path]::GetFileName($in))
                Remove-Item -LiteralPath $in -Force -ErrorAction SilentlyContinue
            }
            $subs = @([System.IO.Directory]::EnumerateDirectories($slotPath))
            if ($subs.Count -eq 1 -and [System.IO.Path]::GetFileName($subs[0]) -eq $name) {
                Merge-Up $subs[0] $slotPath
                $notes.Add("  层级已压平")
            }
            $exes = @(Get-GameExes $slotPath $ignore)
            if ($exes.Count -eq 0) {
                $notes.Add("  警告：解压完成但没找到 exe")
            } else {
                $notes.Add("  主程序：" + (($exes | Select-Object -First 3) -join ","))
                if ($removeArchive) {
                    if ((Test-Path -LiteralPath $work) -and (Move-ToRecycle $work)) { $notes.Add("  源包已移入回收站") }
                }
                $done = $true
            }
        }
        if ($done) {
            return [pscustomobject]@{ 槽位 = $name; 结果 = "成功"; 秒 = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1); 备注 = ($notes -join " | ") }
        }
    }
    return [pscustomobject]@{ 槽位 = $name; 结果 = "失败"; 秒 = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1); 备注 = ($notes -join " | ") }
}
