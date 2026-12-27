#requires -Version 5.1
<#
.SYNOPSIS
    批量纠正脚本编码：.ps1 存 UTF-8 带 BOM，.bat/.cmd 存 UTF-8 无 BOM + CRLF。
.DESCRIPTION
    这台机器控制台代码页是 65001，所以：
      - ps1 无 BOM 会被 PowerShell 5.1 当 ANSI 读 -> 中文乱码、语法报错
      - bat 存成 GBK -> 显示乱码；bat 用 LF 换行 -> cd /d 被截断
    本脚本幂等，重复运行无副作用。
.EXAMPLE
    .\修复编码.ps1 -Paths 'D:\cs复盘文件\整理脚本' -Recurse
    .\修复编码.ps1 -Paths 'D:\cs复盘文件\整理脚本' -DryRun   # 只看要改什么
#>
[CmdletBinding()]
param(
    [string[]]$Paths = @($PSScriptRoot),
    [switch]$Recurse,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

$encNoBom = New-Object System.Text.UTF8Encoding($false)
$encBom   = New-Object System.Text.UTF8Encoding($true)
$strict   = New-Object System.Text.UTF8Encoding($false, $true)

function Get-FileText {
    param([string]$Path)
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        return @{ Text = $encNoBom.GetString($bytes, 3, $bytes.Length - 3); Enc = 'UTF8-BOM'; Bom = $true }
    }
    try {
        $t = $strict.GetString($bytes)
        return @{ Text = $t; Enc = 'UTF8'; Bom = $false }
    }
    catch {
        $gbk = [System.Text.Encoding]::GetEncoding(936)
        return @{ Text = $gbk.GetString($bytes); Enc = 'ANSI/GBK'; Bom = $false }
    }
}

$stats = @{ Changed = 0; Ok = 0; Skipped = 0 }
$rows  = New-Object System.Collections.Generic.List[object]

$files = New-Object System.Collections.Generic.List[System.IO.FileInfo]
foreach ($p in $Paths) {
    if (-not (Test-Path -LiteralPath $p)) { Write-Host "路径不存在: $p" -ForegroundColor Red; continue }
    $item = Get-Item -LiteralPath $p
    if ($item.PSIsContainer) {
        Get-ChildItem -LiteralPath $item.FullName -File -Recurse:$Recurse |
            Where-Object { $_.Extension -in '.ps1', '.psm1', '.bat', '.cmd' } |
            ForEach-Object { $files.Add($_) }
    }
    elseif ($item.Extension -in '.ps1', '.psm1', '.bat', '.cmd') { $files.Add($item) }
}

foreach ($f in $files) {
    $info = Get-FileText -Path $f.FullName
    $text = $info.Text
    $action = '无需改动'

    if ($f.Extension -in '.ps1', '.psm1') {
        if (-not $info.Bom -or $info.Enc -ne 'UTF8-BOM') { $action = '转为 UTF-8 带 BOM' }
    }
    else {
        $needCrlf = ($text -match "`n") -and ($text -notmatch "`r`n")
        $hasBom = $info.Bom
        if ($hasBom -and $needCrlf) { $action = '去 BOM + 转 CRLF' }
        elseif ($hasBom) { $action = '去 BOM' }
        elseif ($needCrlf) { $action = '转 CRLF' }
        if ($info.Enc -ne 'UTF8' -and $info.Enc -ne 'UTF8-BOM') { $action += '（原文为 ' + $info.Enc + '，按 UTF-8 重存）' }
    }

    if ($action -eq '无需改动') { $stats.Ok++; continue }

    $rows.Add([pscustomobject]@{ 文件 = $f.Name; 原编码 = $info.Enc; 动作 = $action })
    if ($DryRun) { $stats.Skipped++; continue }

    if ($f.Extension -in '.ps1', '.psm1') {
        [System.IO.File]::WriteAllText($f.FullName, $text, $encBom)
    }
    else {
        $norm = $text -replace "`r`n", "`n" -replace "`n", "`r`n"
        [System.IO.File]::WriteAllText($f.FullName, $norm, $encNoBom)
    }
    $stats.Changed++
}

if ($rows.Count -gt 0) { $rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Host }
Write-Host ''
Write-Host ('扫描 {0} 个文件：改动 {1}，原本正常 {2}，跳过 {3}（DryRun={4}）' -f $files.Count, $stats.Changed, $stats.Ok, $stats.Skipped, [bool]$DryRun) -ForegroundColor Cyan
