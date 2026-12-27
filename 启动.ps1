# ============================================================
# 启动.ps1 —— 命令行入口（图形界面的等价版）
# 用法：
#   启动.ps1 -List                    列出所有任务模块
#   启动.ps1 -Task T01                执行指定任务
#   启动.ps1 -Task T02 -Root "D:\..." 换根目录
# ============================================================
[CmdletBinding()]
param(
    [string]$Task = "",
    [switch]$List,
    [string]$Root = "D:\cs复盘文件\真红合集",
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$RootDir = $PSScriptRoot
. (Join-Path $RootDir "界面\加载任务.ps1")
$tasks = @(Get-TaskList -TaskDir (Join-Path $RootDir "任务"))

if ($List -or -not $Task) {
    "可用任务（共 {0} 个）：" -f $tasks.Count
    $tasks | Select-Object @{n='编号';e={$_.Id}}, @{n='名称';e={$_.Name}}, @{n='需确认';e={$_.NeedsConfirm}}, @{n='执行方式';e={ if($_.Inline){'内联'}else{$_.Script} }} |
        Format-Table -AutoSize | Out-String -Width 160 | Write-Host
    "用法：.\启动.ps1 -Task T01 [-Root '路径'] [-DryRun]"
    if (-not $Task) { return }
}

# 把 '-Key 值' 形式的数组转成命名参数哈希表（数组 splat 只会按位置传，不行）
function ConvertTo-ParamTable {
    param([string[]]$ArgArray)
    $hp = @{}
    $i = 0
    while ($i -lt $ArgArray.Count) {
        $cur = $ArgArray[$i]
        if ($cur -like '-*') {
            $name = $cur.TrimStart('-')
            if (($i + 1) -lt $ArgArray.Count -and $ArgArray[$i + 1] -notlike '-*') {
                $hp[$name] = $ArgArray[$i + 1]
                $i += 2
                continue
            }
            $hp[$name] = $true
        }
        $i++
    }
    return $hp
}

$target = $tasks | Where-Object { $_.Id -eq $Task.ToUpper() } | Select-Object -First 1
if (-not $target) {
    "找不到任务：$Task（用 -List 查看可用编号）" | Write-Host
    exit 2
}

"开始执行：{0}（{1}）" -f $target.Name, $target.Id | Write-Host

if ($target.Inline) {
    $p = @{ TaskId = $target.Id; Root = $Root; Out = (Join-Path $RootDir '输出') }
    if ($DryRun) { $p['DryRun'] = $true }
    & (Join-Path $RootDir '核心\执行任务.ps1') @p
    exit $LASTEXITCODE
}
else {
    $scriptPath = Join-Path $RootDir $target.Script
    if (-not (Test-Path -LiteralPath $scriptPath)) { "找不到脚本：$scriptPath" | Write-Host; exit 3 }
    $callArgs = @()
    foreach ($a in $target.Args) { $callArgs += ($a -replace '\{Root\}', $Root) }
    $params = ConvertTo-ParamTable -ArgArray $callArgs
    & $scriptPath @params
    exit $LASTEXITCODE
}
