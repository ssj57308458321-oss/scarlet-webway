# ============================================================
# 核心\执行任务.ps1 —— 统一任务执行入口（内联型任务走这里）
# 用法：执行任务.ps1 -TaskId T06 -Root "D:\cs复盘文件\真红合集" [-DryRun]
# 说明：模块式任务（有 Runner）由界面/启动器直接调用目标脚本，不经过本文件。
# ============================================================
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$TaskId,
    [string]$Root = "D:\cs复盘文件\真红合集",
    [string]$Out = "",
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$RootDir = Split-Path $PSScriptRoot -Parent     # 指向 整理脚本\
$TaskDir = Join-Path $RootDir '任务'
if (-not $Out) { $Out = Join-Path $RootDir '输出' }
if (-not (Test-Path -LiteralPath $Out)) { New-Item -ItemType Directory -Path $Out -Force | Out-Null }

$LogFile = Join-Path $Out ('任务日志_{0}_{1}.txt' -f $TaskId, (Get-Date -Format 'yyyyMMdd-HHmmss'))

function Write-TaskLog {
    param([string]$Msg, [string]$Level = 'INFO')
    $line = '[{0}] [{1}] {2}' -f (Get-Date -Format 'HH:mm:ss'), $Level, $Msg
    Write-Host $line
    Add-Content -LiteralPath $script:LogFile -Value $line -Encoding UTF8
}

# ---- 找任务文件并加载 ----
$taskFile = Get-ChildItem -LiteralPath $TaskDir -Filter '*.ps1' |
    Where-Object { $_.Name -like "$TaskId*" } | Select-Object -First 1
if (-not $taskFile) { Write-TaskLog "找不到任务模块：$TaskId" 'ERROR'; exit 2 }

$TaskMeta = $null
. $taskFile.FullName
Write-TaskLog ("任务：{0}（{1}）" -f $TaskMeta.Name, $TaskMeta.Id)

$Ctx = [pscustomobject]@{
    Root   = $Root
    Out    = $Out
    Log    = $LogFile
    DryRun = [bool]$DryRun
}

$sw = [Diagnostics.Stopwatch]::StartNew()
if (Get-Command Invoke-Task -ErrorAction SilentlyContinue) {
    $code = Invoke-Task -Ctx $Ctx
    if ($null -eq $code) { $code = 0 }
}
else {
    Write-TaskLog '该任务没有定义 Invoke-Task，且未配置 Runner，无法执行' 'ERROR'
    $code = 3
}
$sw.Stop()
Write-TaskLog ("结束：退出码 {0}，耗时 {1:N1}s" -f $code, $sw.Elapsed.TotalSeconds)
exit ([int]$code)
