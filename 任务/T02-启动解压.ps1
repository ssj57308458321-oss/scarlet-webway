# 任务模块：② 启动解压
# 字段：Id 唯一标识 / Name 按钮文字 / Order 排序 / Accent(''|Safe|Warn|Danger) /
#       NeedsRoot 传根目录 / NeedsConfirm 先弹确认 / ConfirmText 确认文字 / Runner 执行的脚本+参数

$TaskMeta = [ordered]@{
    Id           = 'T02'
    Name         = '② 启动解压'
    Group        = '解压'
    Order        = 2
    Accent       = 'Warn'
    NeedsRoot    = $true
    NeedsConfirm = $true
    ConfirmText  = '将开始批量解压：解包后会校验 exe，源压缩包移入回收站（可恢复）。确定开始吗？'
    Runner       = @{ Script = '2-批量解压.ps1'; Args = @('-Root','{Root}','-RemoveArchive','-MaxParallel','3' ) }
}