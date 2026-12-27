# 逐个（串行）启动指定槽位，记录：是否存活 / 退出码 / log.txt 是否被本次启动刷新
# 用途：区分"真崩溃"与"并发启动导致的假崩溃"
param(
    [string]$Slots = "",
    [int]$WaitSeconds = 15,
    [string]$OutDir = "$PSScriptRoot\..\输出"
)

$ErrorActionPreference = "Stop"
$listJson = Join-Path $OutDir "槽位清单_最新.json"
$rows = Get-Content -LiteralPath $listJson -Raw -Encoding UTF8 | ConvertFrom-Json
$want = @($Slots -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
if ($want.Count -gt 0) { $rows = @($rows | Where-Object { $want -contains $_.槽位 }) }

function Hex([int]$v) { '0x' + ([Convert]::ToString(($v -band 0xFFFFFFFF), 16).PadLeft(8, '0')) }

$res = @()
foreach ($r in $rows) {
    $dir = $r.路径
    $exe = Get-ChildItem -LiteralPath $dir -Recurse -Filter '*.exe' -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notmatch 'python|vc_redist|unins|chromedriver|notification_helper' } |
        Sort-Object { $_.FullName.Length } | Select-Object -First 1
    if (-not $exe) { continue }
    $gd = $exe.DirectoryName
    $logPath = Join-Path $gd 'log.txt'
    $logBefore = if (Test-Path -LiteralPath $logPath) { (Get-Item -LiteralPath $logPath).LastWriteTime } else { [datetime]::MinValue }
    $start = Get-Date

    $proc = Start-Process -FilePath $exe.FullName -WorkingDirectory $gd -PassThru -WindowStyle Hidden
    $alive = $true
    for ($i = 0; $i -lt ($WaitSeconds * 2); $i++) {
        Start-Sleep -Milliseconds 500
        if ($proc.HasExited) { $alive = $false; break }
    }
    $code = ''
    if (-not $alive) { $code = Hex $proc.ExitCode }
    else { & taskkill /F /T /PID $proc.Id 2>$null | Out-Null }
    Start-Sleep -Milliseconds 400

    # 清掉这个槽位残留
    Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
        Where-Object { $_.ExecutablePath -and $_.ExecutablePath.StartsWith($dir, 'OrdinalIgnoreCase') } |
        ForEach-Object { & taskkill /F /T /PID $_.ProcessId 2>$null | Out-Null }

    $logAfter = if (Test-Path -LiteralPath $logPath) { (Get-Item -LiteralPath $logPath).LastWriteTime } else { [datetime]::MinValue }
    $wroteLog = ($logAfter -gt $logBefore -and $logAfter -gt $start)

    $ver = ''
    $initPy = Join-Path $gd 'renpy\__init__.py'
    if (Test-Path -LiteralPath $initPy) {
        if (Select-String -LiteralPath $initPy -SimpleMatch -Pattern 'version_tuple = (7' -Encoding UTF8 -Quiet) { $ver = 'RenPy7.5' }
        else { $ver = 'RenPy8.x' }
    }
    $logTail = ''
    if ($wroteLog) { $logTail = ((Get-Content -LiteralPath $logPath -Encoding UTF8 | Where-Object { $_ -match 'Renderer:|Vendor:' } | Select-Object -Last 2) -join ' / ') }

    $res += [pscustomobject]@{
        槽位     = $r.槽位
        主程序   = $exe.Name
        结果     = if ($alive) { '存活' } else { '退出' }
        退出码   = $code
        写日志   = $wroteLog
        版本     = $ver
        渲染器   = $logTail
    }
    "{0,-6} {1,-6} {2,10}  写日志={3,-5} {4}" -f $r.槽位, $res[-1].结果, $code, $wroteLog, $ver
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmm'
$csv = Join-Path $OutDir "RenPy诊断_$stamp.csv"
$res | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
"明细：$csv"
