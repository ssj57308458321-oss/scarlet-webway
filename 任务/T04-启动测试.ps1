# 任务模块：④ 启动测试（预演 → 问是否实跑）
# 字段：Id 唯一标识 / Name 按钮文字 / Order 排序 / Accent(''|Safe|Warn|Danger) /
#       NeedsRoot 传根目录 / NeedsConfirm 先弹确认 / ConfirmText 确认文字 /
#       Runner 执行的脚本+参数 / FollowUp 成功后追问是否接着跑的第二段
$TaskMeta = [ordered]@{
    Id           = 'T04'
    Name         = '④ 启动测试'
    Group        = '启动'
    Order        = 4
    Accent       = 'Warn'
    NeedsRoot    = $false
    NeedsConfirm = $false
    ConfirmText  = ''
    Runner       = @{ Script = '3-启动测试.ps1'; Args = @('-WhatIfOnly' ) }
    FollowUp     = @{
        Name        = '④b 启动测试实跑'
        ConfirmText = "启动预演完成。`n`n要现在正式实跑吗？`n`n· 每个槽位启动 15 秒、并发 3 个，约 10 分钟`n· 测试期间游戏窗口隐藏，不会抢前台`n· 崩溃会自动重试 1 次`n· 测完会关掉测试启动的游戏进程`n`n选「是」＝立刻实跑；选「否」＝只看预演结果。"
        Script      = '3-启动测试.ps1'
        Args        = @()
    }
}
