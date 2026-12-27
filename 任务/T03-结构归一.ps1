# 任务模块：③ 结构归一
# 字段：Id 唯一标识 / Name 按钮文字 / Order 排序 / Accent(''|Safe|Warn|Danger) /
#       NeedsRoot 传根目录 / NeedsConfirm 先弹确认 / ConfirmText 确认文字 / Runner 执行的脚本+参数

$TaskMeta = [ordered]@{
    Id           = 'T03'
    Name         = '③ 结构归一'
    Group        = '准备'
    Order        = 3
    Accent       = 'Safe'
    NeedsRoot    = $true
    NeedsConfirm = $true
    ConfirmText  = '将把区间目录名里的乱码 ¬ 改回 ~，并压平多套一层的同名目录。只改名和搬文件，不删内容。确定继续吗？'
    Runner       = @{ Script = '4-结构归一.ps1'; Args = @('-Root','{Root}' ) }
}