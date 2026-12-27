# ============================================================
# 界面\加载任务.ps1 —— 任务发现器：扫描 任务\*.ps1，读出各自的 $TaskMeta
# 界面和启动器共用，新增功能只要往 任务\ 里丢文件，按钮自动出现。
# ============================================================

function Get-TaskList {
    param([string]$TaskDir)

    if (-not (Test-Path -LiteralPath $TaskDir)) { return @() }

    $list = @()
    foreach ($f in (Get-ChildItem -LiteralPath $TaskDir -Filter '*.ps1' | Sort-Object Name)) {
        $TaskMeta = $null
        try { . $f.FullName } catch { Write-Host "任务模块加载失败：$($f.Name) -> $($_.Exception.Message)" -ForegroundColor Red; continue }
        if ($null -eq $TaskMeta) { Write-Host "跳过（无 TaskMeta）：$($f.Name)" -ForegroundColor Yellow; continue }

        $meta = [pscustomobject]@{
            Id           = $TaskMeta.Id
            Name         = $TaskMeta.Name
            Order        = if ($TaskMeta.Order) { [int]$TaskMeta.Order } else { 99 }
            Group        = [string]$TaskMeta.Group
            Accent       = [string]$TaskMeta.Accent
            NeedsRoot    = [bool]$TaskMeta.NeedsRoot
            NeedsConfirm = [bool]$TaskMeta.NeedsConfirm
            ConfirmText  = [string]$TaskMeta.ConfirmText
            Script       = ''
            Args         = @()
            Inline       = $false
            File         = $f.Name
            FollowUp     = $null
        }
        if ($TaskMeta.Runner -and $TaskMeta.Runner.Script) {
            $meta.Script = [string]$TaskMeta.Runner.Script
            $meta.Args = @($TaskMeta.Runner.Args)
        }
        else { $meta.Inline = $true }
        if ($TaskMeta.FollowUp -and $TaskMeta.FollowUp.Script) {
            $meta.FollowUp = [pscustomobject]@{
                Name        = if ($TaskMeta.FollowUp.Name) { [string]$TaskMeta.FollowUp.Name } else { "$($meta.Name)（续）" }
                ConfirmText = [string]$TaskMeta.FollowUp.ConfirmText
                Script      = [string]$TaskMeta.FollowUp.Script
                Args        = @($TaskMeta.FollowUp.Args)
            }
        }
        $list += $meta
        Remove-Variable TaskMeta -ErrorAction SilentlyContinue
    }

    return ($list | Sort-Object Order, Id)
}
