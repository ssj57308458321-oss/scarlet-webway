#requires -Version 5.1
<#
.SYNOPSIS
    脚本骨架生成器：一条命令产出一个符合本机规范的标准 .ps1（带日志、自检、退出码）。
.DESCRIPTION
    生成的文件自动存为 UTF-8 带 BOM（PowerShell 5.1 才不会乱码），
    同时可选生成配套启动 .bat（UTF-8 无 BOM + CRLF，双击即用）。
.EXAMPLE
    .\新建脚本.ps1 -Name '4-清理空目录' -Title '清理空槽位目录'
    .\新建脚本.ps1 -Name '5-校验文件' -Title '校验文件完整性' -Dir 'D:\cs复盘文件\整理脚本' -Force
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[^\\/:*?"<>|]+$')]
    [string]$Name,

    [string]$Title = '',

    [string]$Dir = $PSScriptRoot,

    [switch]$NoBat,

    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$encBom   = New-Object System.Text.UTF8Encoding($true)
$encNoBom = New-Object System.Text.UTF8Encoding($false)

$plain = $Name -replace '\.ps1$', ''
if (-not $Title) { $Title = $plain }
$outFile = Join-Path $Dir ($plain + '.ps1')

if ((Test-Path -LiteralPath $outFile) -and -not $Force) {
    Write-Host "已存在，未覆盖: $outFile" -ForegroundColor Yellow
    Write-Host '需要覆盖请加 -Force' -ForegroundColor Yellow
    exit 2
}

if (-not (Test-Path -LiteralPath $Dir)) { New-Item -ItemType Directory -Path $Dir -Force | Out-Null }

$template = @'
#requires -Version 5.1
<#
.SYNOPSIS
    __TITLE__
.DESCRIPTION
    由 新建脚本.ps1 生成于 __DATE__
    编码规范：本文件必须 UTF-8 带 BOM；配套 .bat 必须 UTF-8 无 BOM + CRLF（本机代码页 65001）
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\__NAME__.ps1
    powershell -ExecutionPolicy Bypass -File .\__NAME__.ps1 -Root 'D:\cs复盘文件\真红合集' -DryRun
#>
[CmdletBinding()]
param(
    [string]$Root = 'D:\cs复盘文件\真红合集',
    [string]$OutDir = '',
    [switch]$DryRun,
    [switch]$SelfTest
)

$ErrorActionPreference = 'Stop'
$script:LogFile = $null

function Write-Log {
    param([string]$Msg, [string]$Level = 'INFO')
    $map = @{ INFO = 'Gray'; OK = 'Green'; WARN = 'Yellow'; ERROR = 'Red' }
    $color = $map[$Level]; if (-not $color) { $color = 'Gray' }
    $line = '[{0}] [{1}] {2}' -f (Get-Date -Format 'HH:mm:ss'), $Level, $Msg
    Write-Host $line -ForegroundColor $color
    if ($script:LogFile) { Add-Content -LiteralPath $script:LogFile -Value $line -Encoding UTF8 }
}

function Initialize-Output {
    if (-not $OutDir) { $OutDir = Join-Path $PSScriptRoot '输出' }
    if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
    $script:LogFile = Join-Path $OutDir ('运行日志_{0}.txt' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    Write-Log "日志文件: $script:LogFile"
    return $OutDir
}

function Test-Ready {
    Write-Log '--- 环境自检 ---'
    Write-Log ('PowerShell 版本: ' + $PSVersionTable.PSVersion)
    if (-not (Test-Path -LiteralPath $Root)) {
        Write-Log "根目录不存在: $Root" 'ERROR'
        return $false
    }
    Write-Log "根目录: $Root"
    # TODO: 在这里加你自己的前置检查（依赖程序存在、磁盘空间、目标文件可读等）
    Write-Log '自检通过' 'OK'
    return $true
}

function Invoke-Main {
    param([string]$Out)

    # TODO: 主逻辑从这里开始
    # 只预演：if ($DryRun) { 打印计划; return 0 }
    Write-Log 'TODO: 主逻辑尚未实现' 'WARN'
    return 0
}

# ============================ 入口 ============================
$sw = [Diagnostics.Stopwatch]::StartNew()
$out = Initialize-Output

if ($SelfTest) {
    if (Test-Ready) { $code = 0 } else { $code = 1 }
}
else {
    if (-not (Test-Ready)) { $code = 1 }
    else { $code = Invoke-Main -Out $out }
}

$sw.Stop()
if ($code -eq 0) { Write-Log ('完成，耗时 {0:N1}s' -f $sw.Elapsed.TotalSeconds) 'OK' }
else { Write-Log ('结束，耗时 {0:N1}s，退出码 {1}' -f $sw.Elapsed.TotalSeconds, $code) 'ERROR' }
exit $code
'@

$content = $template.Replace('__TITLE__', $Title).Replace('__NAME__', $plain).Replace('__DATE__', (Get-Date -Format 'yyyy-MM-dd HH:mm'))
[System.IO.File]::WriteAllText($outFile, $content, $encBom)
Write-Host "已生成: $outFile" -ForegroundColor Green

if (-not $NoBat) {
    $batFile = Join-Path $Dir ($plain + '.bat')
    $bat = "@echo off`r`nchcp 65001 >nul`r`ncd /d `"%~dp0`"`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"%~dp0$plain.ps1`" %*`r`npause`r`n"
    [System.IO.File]::WriteAllText($batFile, $bat, $encNoBom)
    Write-Host "已生成: $batFile" -ForegroundColor Green
}

Write-Host ''
Write-Host '下一步：' -ForegroundColor Cyan
Write-Host '  1) 编辑生成的文件，把 Test-Ready / Invoke-Main 里的 TODO 换成真实逻辑'
Write-Host "  2) 自检：.\$plain.ps1 -SelfTest"
Write-Host "  3) 预演：.\$plain.ps1 -DryRun"
Write-Host "  4) 实跑：.\$plain.ps1"
exit 0
