# 任务模块：① 文件检索
# 字段：Id 唯一标识 / Name 按钮文字 / Order 排序 / Accent(''|Safe|Warn|Danger) /
#       NeedsRoot 传根目录 / NeedsConfirm 先弹确认 / ConfirmText 确认文字 / Runner 执行的脚本+参数

$TaskMeta = [ordered]@{
    Id           = 'T01'
    Name         = '① 文件检索'
    Group        = '检查'
    Order        = 1
    Accent       = 'Safe'
    NeedsRoot    = $true
    NeedsConfirm = $false
    ConfirmText  = ''
    Runner       = @{ Script = '1-文件检索.ps1'; Args = @('-Root','{Root}' ) }
}