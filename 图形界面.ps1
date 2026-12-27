# ============================================================
# 图形界面.ps1 —— 真红网道（猩红终端皮肤版）
# 视觉：明日方舟式冷峻工业 UI + 东方芙兰朵露主题（暗底 / 米白方砖 / 猩红 / 四色晶翼）
# 界面只负责"外壳"：按钮由 任务\ 目录里的模块自动生成，新增功能不用改这里。
# 双击：图形界面.bat    命令行：powershell -ExecutionPolicy Bypass -File 图形界面.ps1
# ============================================================
param(
    [string]$Root = "E:\cs复盘文件\真红合集",
    [switch]$SelfTest,
    [switch]$Shot,
    [switch]$ShotRunning,
    [string]$ShotSimilar = '',
    [string]$ShotSub = '',
    [string]$ShotTag = '',
    [string]$ShotOrder = 'score',
    [switch]$ShotHuman,
    [switch]$ShotSites,
    [switch]$ShotGames,
    [string]$ShotFind = '',
    [string]$ShotPatch = '',
    [string]$ShotPatchDir = '',
    [string]$ShotCompare = '',
    [string]$ShotFindUi = '',
    [string]$ShotFindNarrow = '',
    [switch]$ScanOnce,
    [string]$ScanResultPath = ''
)

$ErrorActionPreference = "Stop"
# ---- 藏掉宿主控制台：双击启动时不要弹出那个空白的 PowerShell 窗口 ----
if (-not ($Shot -or $ShotRunning -or $SelfTest -or $ShotSimilar -or $ShotSub -or $ShotTag -or $ShotSites -or $ShotGames -or $ShotFind -or $ShotFindUi -or $ShotFindNarrow -or $ShotPatch -or $ShotCompare -or $ScanOnce)) {
    try {
        Add-Type -Name ConsoleHide -Namespace Scarlet -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern System.IntPtr GetConsoleWindow();
[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool ShowWindow(System.IntPtr hWnd, int nCmdShow);
[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool IsWindowVisible(System.IntPtr hWnd);
'@
        $h = [Scarlet.ConsoleHide]::GetConsoleWindow()
        if ($h -ne [IntPtr]::Zero) { [void][Scarlet.ConsoleHide]::ShowWindow($h, 0) }
    } catch { }
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

# 任务栏独立身份：不设的话窗口会被并到 powershell.exe 的图标下
try {
    Add-Type -Name AppId -Namespace Scarlet -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("shell32.dll", SetLastError = true, CharSet = System.Runtime.InteropServices.CharSet.Unicode)]
public static extern int SetCurrentProcessExplicitAppUserModelID(string AppID);
'@
    [void][Scarlet.AppId]::SetCurrentProcessExplicitAppUserModelID("Scarlet.Webway.Desktop")
} catch { }

$RootDir = $PSScriptRoot
$TaskDir = Join-Path $RootDir "任务"
$OutDir  = Join-Path $RootDir "输出"
$ArtDir  = Join-Path $RootDir "界面素材"
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

# ---- 性能验收探针（默认全关；只有设了 SCARLET_GAMELIST_LOG 才写日志）----
# 用途：量「打开游戏列表要多久、打开和滚动时 UI 线程卡多久」，优化前后用同一口径对比。
$script:glTraceOn = [bool]$env:SCARLET_GAMELIST_LOG
$script:glTraceFile = Join-Path $OutDir '_游戏列表时序.log'
$script:glFirstPaint = $false
$script:dlCount = 0
$script:dlMs = 0.0
function script:Write-GameListTrace([string]$msg) {
    if (-not $script:glTraceOn) { return }
    try {
        Add-Content -LiteralPath $script:glTraceFile -Value ((Get-Date -Format 'HH:mm:ss.fff') + ' ' + $msg)
    } catch { }
}

# UI 线程心跳：定时器每 15ms 触发一次，两次触发之间超过阈值的空档就是一次「卡顿」。
$script:hbTimer = $null
$script:hbLast = [DateTime]::UtcNow
$script:hbThreshold = 50
$script:hbMaxGap = 0.0
$script:hbStallCount = 0
function script:Start-UiHeartbeat([int]$thresholdMs = 50) {
    if (-not $script:glTraceOn) { return }
    if ($null -ne $script:hbTimer) { return }
    $script:hbThreshold = $thresholdMs
    $script:hbMaxGap = 0.0
    $script:hbStallCount = 0
    $script:hbLast = [DateTime]::UtcNow
    $script:hbTimer = New-Object System.Windows.Forms.Timer
    $script:hbTimer.Interval = 15
    $script:hbTimer.add_Tick({
        $now = [DateTime]::UtcNow
        $gap = ($now - $script:hbLast).TotalMilliseconds
        $script:hbLast = $now
        if ($gap -gt $script:hbMaxGap) { $script:hbMaxGap = $gap }
        if ($gap -ge $script:hbThreshold) {
            $script:hbStallCount++
            Write-GameListTrace ('STALL ' + [int]$gap + 'ms')
        }
    })
    $script:hbTimer.Start()
    Write-GameListTrace 'HEARTBEAT on'
}
function script:Stop-UiHeartbeat([string]$tag) {
    if ($null -eq $script:hbTimer) { return }
    try { $script:hbTimer.Stop(); $script:hbTimer.Dispose() } catch { }
    $script:hbTimer = $null
    Write-GameListTrace ("HEARTBEAT off $tag stalls=$($script:hbStallCount) maxGap=" + [int]$script:hbMaxGap + 'ms')
}
function script:Reset-Heartbeat([string]$tag) {
    if ($null -eq $script:hbTimer) { return }
    Write-GameListTrace ("HEARTBEAT mark $tag stalls=$($script:hbStallCount) maxGap=" + [int]$script:hbMaxGap + 'ms')
    $script:hbStallCount = 0
    $script:hbMaxGap = 0.0
    $script:hbLast = [DateTime]::UtcNow
}


# Python 解释器三档：开发机 venv -> 交付包内置嵌入式 工具\python\python.exe -> PATH 上的 python
$pyRoot = Split-Path -Parent $RootDir
$script:PyExe = Join-Path $pyRoot "工具\venv\Scripts\python.exe"
if (-not (Test-Path -LiteralPath $script:PyExe)) {
    $embPy = Join-Path $pyRoot "工具\python\python.exe"
    if (Test-Path -LiteralPath $embPy) { $script:PyExe = $embPy } else { $script:PyExe = "python" }
}

# 全局兜底：任何未被局部 try/catch 接住的异常，先把完整类型 + 堆栈落盘，避免只弹黑框拿不到信息
try {
    [System.Windows.Forms.Application]::SetUnhandledExceptionMode([System.Windows.Forms.UnhandledExceptionMode]::CatchException)
    [System.Windows.Forms.Application]::add_ThreadException({
        param($s, $e)
        try {
            $f = Join-Path $OutDir '未处理异常.txt'
            $detail = $e.Exception.ToString()
            try {
                if ($e.Exception.PSObject.Properties['InvocationInfo'] -and $e.Exception.InvocationInfo) {
                    $detail += "`n`n位置:`n" + $e.Exception.InvocationInfo.PositionMessage
                }
                if ($e.Exception.PSObject.Properties['ScriptStackTrace']) {
                    $detail += "`n`n脚本堆栈:`n" + $e.Exception.ScriptStackTrace
                }
            } catch { }
            ("时间: {0}`n{1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $detail) |
                Out-File -LiteralPath $f -Append -Encoding UTF8
        } catch { }
    })
    [AppDomain.CurrentDomain]::add_UnhandledException({
        param($s, $e)
        try {
            $f = Join-Path $OutDir '未处理异常.txt'
            ("时间: {0}`n{1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $e.ExceptionObject.ToString()) |
                Out-File -LiteralPath $f -Append -Encoding UTF8
        } catch { }
    })
} catch { }

# 宿主 exe 是无控制台的 WinForms 进程，访问 Console 句柄会抛 IOException「句柄无效」；
# 所有 Console 读写都走下面的安全包装，探测一次不可用就全程跳过
$script:ConsoleOk = $true
try { [void][Console]::OutputEncoding } catch { $script:ConsoleOk = $false }

function script:Get-ConsoleEncoding {
    if (-not $script:ConsoleOk) { return $null }
    try { return [Console]::OutputEncoding } catch { $script:ConsoleOk = $false; return $null }
}
function script:Set-ConsoleUtf8 {
    if (-not $script:ConsoleOk) { return }
    try { [Console]::OutputEncoding = (New-Object System.Text.UTF8Encoding($false)) } catch { $script:ConsoleOk = $false }
}
function script:Restore-ConsoleEncoding($enc) {
    if (-not $script:ConsoleOk) { return }
    try { if ($null -ne $enc) { [Console]::OutputEncoding = $enc } } catch { $script:ConsoleOk = $false }
}
function script:Write-ConsoleLine($msg) {
    if (-not $script:ConsoleOk) { return }
    try { [Console]::Out.WriteLine($msg) } catch { $script:ConsoleOk = $false }
}

# 落盘诊断日志：宿主是无控制台进程，Console.Out 句柄无效会被丢弃；Append-Log 又定义在脚本后部。
# 启动段/函数内都可用，直接追加到 输出\诊断日志.txt，重启后可回传定位挂载问题。
function script:Write-DiagFile([string]$msg) {
    try {
        $diagDir = Join-Path $RootDir '输出'
        if (-not (Test-Path -LiteralPath $diagDir)) { New-Item -ItemType Directory -Path $diagDir -Force | Out-Null }
        $diagFile = Join-Path $diagDir '诊断日志.txt'
        $line = ('{0}  {1}' -f (Get-Date -Format 'HH:mm:ss'), $msg)
        Add-Content -LiteralPath $diagFile -Value $line -Encoding UTF8
    } catch { }
}

# 统一自定义窗口模态宿主：
# - 自动挂主窗口/父窗口，避免对话框掉到主程序后面；
# - 不在任务栏单独占图标；
# - 一级窗口居中到右侧工作区，而不是压在左侧导航上；
# - ShowDialog 返回后兜底恢复 owner，避免异常关闭后主窗口残留禁用。
# 系统文件框、文件夹框和 MessageBox 不走这里。
function script:Show-AppDialog {
    param(
        [System.Windows.Forms.Form]$Dialog,
        $Owner = $null,
        [switch]$CenterInWorkspace,
        [switch]$Modeless
    )
    if ($null -eq $Dialog) { return [System.Windows.Forms.DialogResult]::Cancel }
    if ($null -eq $Owner) { $Owner = $script:MainForm }

    try { $Dialog.ShowInTaskbar = $false } catch { }
    try {
        if ($null -ne $Owner -and -not $Owner.IsDisposed -and $Owner.TopMost) {
            $Dialog.TopMost = $true
        }
    } catch { }

    $positioned = $false
    $workspace = $script:MainWorkspace
    if ($CenterInWorkspace -and $Owner -eq $script:MainForm -and
        $null -ne $workspace -and -not $workspace.IsDisposed -and $workspace.Visible) {
        try {
            $wp = $workspace.RectangleToScreen($workspace.ClientRectangle)
            $x = $wp.Left + [math]::Max(8, [int](($wp.Width - $Dialog.Width) / 2))
            $y = $wp.Top + [math]::Max(8, [int](($wp.Height - $Dialog.Height) / 2))
            $Dialog.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
            $Dialog.Location = New-Object System.Drawing.Point($x, $y)
            $positioned = $true
        } catch { }
    }
    if (-not $positioned) {
        try { $Dialog.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent } catch { }
    }

    if ($Modeless) {
        if ($null -ne $Owner -and -not $Owner.IsDisposed) {
            $Dialog.Show($Owner)
        } else {
            $Dialog.Show()
        }
        return
    }

    try {
        if ($null -ne $Owner -and -not $Owner.IsDisposed) {
            return $Dialog.ShowDialog($Owner)
        }
        return $Dialog.ShowDialog()
    } finally {
        if ($null -ne $Owner -and -not $Owner.IsDisposed) {
            try { $Owner.Enabled = $true } catch { }
        }
    }
}

# 截图验收/离屏测试时仍走独立窗；真实主窗口可见时才允许内嵌。
function script:Test-AppPageAvailable([string]$shotPath = '') {
    if ($shotPath) { return $false }
    $workspace = $script:MainWorkspace
    return ($null -ne $workspace -and -not $workspace.IsDisposed -and $workspace.Visible)
}

# 主功能页内嵌：把原本独立的 Form 变成右侧工作区里的 Fill 子页。
# 只用于“找游戏 / 游戏列表”这类主页面；设置、选文件等仍走 Show-AppDialog。
function script:Show-AppPage {
    param(
        [System.Windows.Forms.Form]$Page,
        $Owner = $null
    )
    if ($null -eq $Page) { return }

    $workspace = $script:MainWorkspace
    $canEmbed = ($null -ne $workspace -and -not $workspace.IsDisposed -and $workspace.Visible)

    if (-not $canEmbed) {
        [void](Show-AppDialog $Page $Owner -CenterInWorkspace -Modeless)
        return
    }

    try {
        $Page.ShowInTaskbar = $false
        $Page.TopLevel = $false
        $Page.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
        $Page.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
        $Page.Location = New-Object System.Drawing.Point(0, 0)
        $Page.Dock = [System.Windows.Forms.DockStyle]::Fill
        $Page.add_FormClosed({
            try {
                if ($script:ActivePageForm -eq $Page) { $script:ActivePageForm = $null }
            } catch { }
        })
        $workspace.Controls.Add($Page)
        $Page.BringToFront()
        $Page.Show()
        $script:ActivePageForm = $Page
    } catch {
        Write-DiagFile ("内嵌页面失败，回退独立窗口：" + ($_ | Out-String))
        try {
            if ($Page.TopLevel -eq $false -and $Page.Parent -ne $null) {
                $workspace.Controls.Remove($Page)
            }
        } catch { }
        [void](Show-AppDialog $Page $Owner -CenterInWorkspace -Modeless)
    }
}

# 统一给列表挂上暗色主题滚动条。
# ListView 自带的是 Windows 系统浅灰条，跟暗底界面完全不搭；
# 这里盖一层同尺寸的自绘控件，列宽、行高、滚动范围、翻页行为一点不变，只换外观。
function script:Add-ThemedScrollBar {
    param(
        [System.Windows.Forms.ListView]$ListView,
        [System.Windows.Forms.Control]$Container = $null
    )
    if ($null -eq $ListView) { return $null }
    if ($null -eq $Container) { $Container = $ListView.Parent }
    if ($null -eq $Container) { return $null }
    # 已经在挂了就不重复
    foreach ($c in $Container.Controls) {
        if ($c -is [Scarlet.ThemedScrollBar] -and $c.Target -eq $ListView) { return $c }
    }
    $sb = New-Object Scarlet.ThemedScrollBar
    $sb.Target = $ListView
    $sb.BackColor = $ListView.BackColor
    [void]$Container.Controls.Add($sb)
    # WinForms 里先加入的控件才在 z-order 顶层；这个覆盖层后加会垫在列表底下，
    # 必须显式提到最前，否则原生浅灰滚动条照样露出来。
    $sb.BringToFront()
    return $sb
}

# 旧功能页统一视觉：页头、深色列表、输入控件和按钮。只处理标准 WinForms 控件，
# 已自绘的主界面/游戏列表/网站页不调用，避免覆盖原有绘制逻辑。
function script:Style-SecondaryButton {
    param(
        [System.Windows.Forms.Button]$Button,
        [switch]$Primary
    )
    if ($null -eq $Button) { return }
    $Button.FlatStyle = 'Flat'
    $Button.FlatAppearance.BorderSize = 1
    $Button.Cursor = [System.Windows.Forms.Cursors]::Hand
    $Button.Font = New-Object System.Drawing.Font($F_MAIN, 9.25)
    if ($Primary) {
        $Button.BackColor = $C_DEEP
        $Button.ForeColor = $C_WHITE
        $Button.FlatAppearance.BorderColor = $C_GOLD
        $Button.FlatAppearance.MouseOverBackColor = $C_CRIMSON
        $Button.FlatAppearance.MouseDownBackColor = $C_DEEP
    }
    else {
        $Button.BackColor = $C_DARK_BTN
        $Button.ForeColor = $C_INK
        $Button.FlatAppearance.BorderColor = $C_LINE
        $Button.FlatAppearance.MouseOverBackColor = $C_PANEL_HI
        $Button.FlatAppearance.MouseDownBackColor = $C_PANEL
    }
}

# 内嵌二级页统一返回键：固定在底部操作条/页面右下角，避免各页分别放在顶部或左侧。
function script:Set-EmbeddedBackButton {
    param(
        [Parameter(Mandatory = $true)][System.Windows.Forms.Form]$Form,
        [Parameter(Mandatory = $true)][System.Windows.Forms.Button]$Button,
        [int]$ButtonWidth = 136,
        [int]$ButtonHeight = 36,
        [int]$RightMargin = 18
    )
    if ($null -eq $Form -or $null -eq $Button) { return }

    $Button.Text = '返回主菜单'
    $Button.Width = $ButtonWidth
    $Button.Height = $ButtonHeight
    $Button.Cursor = [System.Windows.Forms.Cursors]::Hand
    $Button.Font = New-Object System.Drawing.Font($F_MAIN, 9.5, [System.Drawing.FontStyle]::Bold)
    $Button.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $Button.UseVisualStyleBackColor = $false
    $Button.BackColor = $C_BG
    $Button.ForeColor = $C_INK
    $Button.FlatAppearance.BorderSize = 0
    $Button.FlatAppearance.MouseOverBackColor = $C_PANEL_HI
    $Button.FlatAppearance.MouseDownBackColor = $C_PANEL
    try { $Button.ResizeRedraw = $true } catch { }

    # 自绘返回键：克制的金色描边、左侧回退箭头和右上小切角，跟主界面几何语汇一致。
    if (-not $Button.PSObject.Properties['ScarletBackOwnerDraw']) {
        $Button | Add-Member -MemberType NoteProperty -Name ScarletBackOwnerDraw -Value $true
        $Button | Add-Member -MemberType NoteProperty -Name BackHover -Value $false
        $Button | Add-Member -MemberType NoteProperty -Name BackPressed -Value $false

        $Button.add_MouseEnter({ param($s, $e) $s.BackHover = $true; $s.Invalidate() })
        $Button.add_MouseLeave({ param($s, $e) $s.BackHover = $false; $s.BackPressed = $false; $s.Invalidate() })
        $Button.add_MouseDown({ param($s, $e) $s.BackPressed = $true; $s.Invalidate() })
        $Button.add_MouseUp({ param($s, $e) $s.BackPressed = $false; $s.Invalidate() })

        $Button.add_Paint({
            param($s, $e)
            try {
                $g = $e.Graphics
                $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
                $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit

                $w = [int]$s.Width
                $h = [int]$s.Height
                $parentBg = $C_BG
                if ($null -ne $s.Parent) { $parentBg = $s.Parent.BackColor }

                $clearBrush = New-Object System.Drawing.SolidBrush($parentBg)
                $g.FillRectangle($clearBrush, 0, 0, $w, $h)
                $clearBrush.Dispose()

                $notch = 7
                $depth = 3
                $faceY = 0
                if ($s.BackPressed) { $faceY = 2 }
                $faceH = $h - $depth

                $buildPath = {
                    param([int]$Py, [int]$Ph)
                    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
                    $top = $Py
                    $bottom = $Py + $Ph - 1
                    $right = $w - 1
                    $p.AddLine(0, $top, ($right - $notch), $top)
                    $p.AddLine(($right - $notch), $top, $right, ($top + $notch))
                    $p.AddLine($right, ($top + $notch), $right, $bottom)
                    $p.AddLine($right, $bottom, 0, $bottom)
                    $p.AddLine(0, $bottom, 0, $top)
                    $p.CloseFigure()
                    return $p
                }

                if (-not $s.Enabled) {
                    $c1 = [System.Drawing.Color]::FromArgb(255, 42, 33, 46)
                    $c2 = [System.Drawing.Color]::FromArgb(255, 30, 23, 34)
                    $edgeColor = [System.Drawing.Color]::FromArgb(255, 43, 32, 31)
                    $borderA = 70
                    $goldA = 90
                    $textColor = $C_GREY
                }
                elseif ($s.BackPressed) {
                    $c1 = [System.Drawing.Color]::FromArgb(255, 36, 25, 39)
                    $c2 = [System.Drawing.Color]::FromArgb(255, 52, 31, 45)
                    $edgeColor = [System.Drawing.Color]::FromArgb(255, 31, 22, 29)
                    $borderA = 210
                    $goldA = 235
                    $textColor = $C_WHITE
                }
                elseif ($s.BackHover) {
                    $c1 = [System.Drawing.Color]::FromArgb(255, 86, 48, 66)
                    $c2 = [System.Drawing.Color]::FromArgb(255, 52, 34, 57)
                    $edgeColor = [System.Drawing.Color]::FromArgb(255, 126, 86, 47)
                    $borderA = 235
                    $goldA = 255
                    $textColor = $C_WHITE
                }
                else {
                    $c1 = [System.Drawing.Color]::FromArgb(255, 61, 45, 65)
                    $c2 = [System.Drawing.Color]::FromArgb(255, 38, 28, 43)
                    $edgeColor = [System.Drawing.Color]::FromArgb(255, 94, 66, 38)
                    $borderA = 155
                    $goldA = 185
                    $textColor = $C_INK
                }

                # 投影 + 底部键帽厚度，按下时厚度收缩、字面下沉。
                if ($s.Enabled -and -not $s.BackPressed) {
                    $shadowPath = & $buildPath 2 $h
                    $shadowBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(72, 0, 0, 0))
                    $g.FillPath($shadowBrush, $shadowPath)
                    $shadowBrush.Dispose()
                    $shadowPath.Dispose()
                }

                $basePath = & $buildPath 0 $h
                $edgeBrush = New-Object System.Drawing.SolidBrush($edgeColor)
                $g.FillPath($edgeBrush, $basePath)
                $edgeBrush.Dispose()
                $basePath.Dispose()

                $facePath = & $buildPath $faceY $faceH
                $faceRect = New-Object System.Drawing.Rectangle 0, $faceY, $w, $faceH
                $fillBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush($faceRect, $c1, $c2, 90.0)
                $g.FillPath($fillBrush, $facePath)
                $fillBrush.Dispose()

                $borderColor = [System.Drawing.Color]::FromArgb($borderA, $C_GOLD.R, $C_GOLD.G, $C_GOLD.B)
                $borderPen = New-Object System.Drawing.Pen($borderColor, 1.0)
                $g.DrawPath($borderPen, $facePath)
                $borderPen.Dispose()

                # 顶部高光和底部内阴影强化键帽弧面。
                $hiColor = [System.Drawing.Color]::FromArgb(34, 255, 244, 226)
                $hiPen = New-Object System.Drawing.Pen($hiColor, 1.0)
                $g.DrawLine($hiPen, 2, ($faceY + 1), ($w - $notch - 2), ($faceY + 1))
                $hiPen.Dispose()

                $shadeColor = [System.Drawing.Color]::FromArgb(92, 18, 12, 20)
                $shadePen = New-Object System.Drawing.Pen($shadeColor, 1.0)
                $g.DrawLine($shadePen, 2, ($faceY + $faceH - 2), ($w - 3), ($faceY + $faceH - 2))
                $shadePen.Dispose()

                $txt = [string]$s.Text
                $textSize = [System.Windows.Forms.TextRenderer]::MeasureText($g, $txt, $s.Font)
                $chevBox = 10
                $gap = 7
                $groupW = $chevBox + $gap + $textSize.Width
                $startX = [int][Math]::Floor(($w - $groupW) / 2)
                $cy = $faceY + [int][Math]::Floor($faceH / 2)

                $chevColor = [System.Drawing.Color]::FromArgb($goldA, $C_GOLD.R, $C_GOLD.G, $C_GOLD.B)
                $chevPen = New-Object System.Drawing.Pen($chevColor, 2.0)
                $chevPen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
                $chevPen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
                $cx = $startX + 4
                $g.DrawLine($chevPen, ($cx + 4), ($cy - 5), ($cx - 1), $cy)
                $g.DrawLine($chevPen, ($cx - 1), $cy, ($cx + 4), ($cy + 5))
                $chevPen.Dispose()

                $textRect = New-Object System.Drawing.Rectangle(($startX + $chevBox + $gap - 2), $faceY, ($textSize.Width + 6), $faceH)
                $flags = [System.Windows.Forms.TextFormatFlags]::Left -bor
                         [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor
                         [System.Windows.Forms.TextFormatFlags]::NoPrefix -bor
                         [System.Windows.Forms.TextFormatFlags]::NoPadding
                [System.Windows.Forms.TextRenderer]::DrawText($g, $txt, $s.Font, $textRect, $textColor, $flags)

                $facePath.Dispose()
            } catch { }
        })
    }

    $relocate = {
        try {
            $parent = $Button.Parent
            if ($null -eq $parent) { $parent = $Form }
            $w = [int]$parent.ClientSize.Width
            $h = [int]$parent.ClientSize.Height
            $x = [Math]::Max(8, $w - $ButtonWidth - $RightMargin)

            if ($parent -is [System.Windows.Forms.Form]) {
                $y = [Math]::Max(8, $h - $ButtonHeight - 9)
                $Button.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor
                                 [System.Windows.Forms.AnchorStyles]::Right
            }
            else {
                $y = [Math]::Max(6, [int][Math]::Floor(($h - $ButtonHeight) / 2))
                $Button.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor
                                 [System.Windows.Forms.AnchorStyles]::Right
            }
            $Button.SetBounds($x, $y, $ButtonWidth, $ButtonHeight)
            $Button.BringToFront()
        } catch { }
    }.GetNewClosure()

    & $relocate
    $Form.add_Shown($relocate)
    $Form.add_Resize($relocate)
    if ($null -ne $Button.Parent -and $Button.Parent -ne $Form) {
        $Button.Parent.add_Resize($relocate)
    }
}

function script:Format-SecondaryListView {
    param([System.Windows.Forms.ListView]$ListView)
    if ($null -eq $ListView) { return }
    if ($ListView.PSObject.Properties['ScarletHeaderInstalled']) { return }
    $ListView | Add-Member -MemberType NoteProperty -Name ScarletHeaderInstalled -Value $true

    $ListView.OwnerDraw = $false
    $ListView.HeaderStyle = [System.Windows.Forms.ColumnHeaderStyle]::None
    $ListView.BackColor = $C_LOG
    $ListView.ForeColor = [System.Drawing.Color]::FromArgb(214, 210, 226)
    $ListView.BorderStyle = [System.Windows.Forms.BorderStyle]::None
    $ListView.FullRowSelect = $true
    $ListView.HideSelection = $false

    $bar = New-Object System.Windows.Forms.Panel
    $bar.BackColor = $C_PANEL
    $bar.Height = 34

    $labels = @()
    $x = 10
    for ($i = 0; $i -lt $ListView.Columns.Count; $i++) {
        $col = $ListView.Columns[$i]
        $lbl = New-Object System.Windows.Forms.Label
        $lbl.Text = [string]$col.Text
        $lbl.ForeColor = $C_GREY
        $lbl.Font = New-Object System.Drawing.Font($F_MAIN, 8.75, [System.Drawing.FontStyle]::Bold)
        $lbl.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
        $lbl.BackColor = [System.Drawing.Color]::Transparent
        # AutoSize 默认是 true：宽度会被文字撑开、而高度被我们钉死 34px，
        # 结果「需登录」这种三字列头就被折成两行。这里关掉 AutoSize，改成
        # 下面按实测文字宽度算标签宽。
        $lbl.AutoSize = $false
        $lbl.AutoEllipsis = $true
        [void]$bar.Controls.Add($lbl)
        $labels += $lbl
        $x += [int]$col.Width
    }

    # 列头标签宽度：列宽 - 8 起底，但不许窄到折行。
    # 本机 9pt 汉字实际渲染约 14px/字，三个字就是 42px，
    # 54px 的列扣掉内边距只剩 46px，硬写死宽度就会被折成「需登/录」。
    # 按 TextRenderer 量出来的实际宽度兜底，列头放不下就放宽标签。
    $fitWidth = {
        param($lbl, [int]$colW)
        $w = [Math]::Max(24, $colW - 8)
        try {
            $tw = [System.Windows.Forms.TextRenderer]::MeasureText($lbl.Text, $lbl.Font).Width
            if ($tw -gt $w) { $w = $tw + 4 }
        } catch { }
        return $w
    }

    # 先按实测宽度摆一次
    $xPos = 10
    for ($i = 0; $i -lt $labels.Count -and $i -lt $ListView.Columns.Count; $i++) {
        $labels[$i].SetBounds($xPos, 0, (& $fitWidth $labels[$i] ([int]$ListView.Columns[$i].Width)), $bar.Height)
        $xPos += [int]$ListView.Columns[$i].Width
    }

    $bar.add_Paint({
        param($s, $e)
        try {
            $pen = New-Object System.Drawing.Pen($C_LINE, 1)
            $e.Graphics.DrawLine($pen, 0, $s.Height - 1, $s.Width, $s.Height - 1)
            $pen.Dispose()
        } catch { }
    }.GetNewClosure())

    $syncColumns = {
        try {
            $xPos = 10
            for ($i = 0; $i -lt $labels.Count -and $i -lt $ListView.Columns.Count; $i++) {
                $labels[$i].Left = $xPos
                $labels[$i].Width = (& $fitWidth $labels[$i] ([int]$ListView.Columns[$i].Width))
                $xPos += [int]$ListView.Columns[$i].Width
            }
        } catch { }
    }.GetNewClosure()
    $ListView.add_ColumnWidthChanged($syncColumns)

    $parent = $ListView.Parent
    if ($null -ne $parent -and $ListView.Dock -eq [System.Windows.Forms.DockStyle]::Fill) {
        $childIndex = $parent.Controls.GetChildIndex($ListView)
        $parent.Controls.Remove($ListView)

        $listHost = New-Object System.Windows.Forms.Panel
        $listHost.Dock = [System.Windows.Forms.DockStyle]::Fill
        $listHost.BackColor = $C_LOG
        $parent.Controls.Add($listHost)
        $parent.Controls.SetChildIndex($listHost, $childIndex)

        $ListView.Dock = [System.Windows.Forms.DockStyle]::Fill
        $bar.Dock = [System.Windows.Forms.DockStyle]::Top
        $listHost.Controls.Add($ListView)
        $listHost.Controls.Add($bar)
    }
    elseif ($null -ne $parent) {
        $bar.SetBounds($ListView.Left, $ListView.Top, $ListView.Width, $bar.Height)
        $bar.Anchor = $ListView.Anchor
        $ListView.Top += $bar.Height
        $ListView.Height = [Math]::Max(40, $ListView.Height - $bar.Height)
        $parent.Controls.Add($bar)
        $bar.BringToFront()
    }
}

function script:Initialize-SecondaryPage {
    param(
        [System.Windows.Forms.Form]$Form,
        [string]$Title,
        [string]$Kicker = 'SCARLET WEBWAY',
        [switch]$NoHeader
    )
    if ($null -eq $Form) { return }

    $Form.BackColor = $C_BG
    $Form.ForeColor = $C_INK
    if (-not $Form.Font) { $Form.Font = New-Object System.Drawing.Font($F_MAIN, 9) }

    # 顶部/底部停靠条与主工作区同底，用细线分区，不再保留旧版灰蓝面板块。
    foreach ($ctl in @($Form.Controls)) {
        if ($ctl -is [System.Windows.Forms.Panel] -and
            ($ctl.Dock -eq [System.Windows.Forms.DockStyle]::Top -or
             $ctl.Dock -eq [System.Windows.Forms.DockStyle]::Bottom)) {
            $ctl.BackColor = $C_BG
            $dock = $ctl.Dock
            $ctl.add_Paint({
                param($s, $e)
                try {
                    $pen = New-Object System.Drawing.Pen($C_LINE, 1)
                    if ($s.Dock -eq [System.Windows.Forms.DockStyle]::Bottom) {
                        $e.Graphics.DrawLine($pen, 0, 0, $s.Width, 0)
                    }
                    else {
                        $e.Graphics.DrawLine($pen, 0, $s.Height - 1, $s.Width, $s.Height - 1)
                    }
                    $pen.Dispose()
                } catch { }
            }.GetNewClosure())
        }
    }

    if (-not $NoHeader -and $Title) {
        $header = New-Object System.Windows.Forms.Panel
        $header.Dock = [System.Windows.Forms.DockStyle]::Top
        $header.Height = 58
        $header.BackColor = $C_BG

        $gem = New-Object System.Windows.Forms.Label
        $gem.Text = '◆'
        $gem.ForeColor = $C_GOLD
        $gem.Font = New-Object System.Drawing.Font($F_MAIN, 8)
        $gem.SetBounds(18, 15, 18, 18)
        $gem.BackColor = [System.Drawing.Color]::Transparent

        $kickerLbl = New-Object System.Windows.Forms.Label
        $kickerLbl.Text = $Kicker
        $kickerLbl.ForeColor = $C_GOLD
        $kickerLbl.Font = New-Object System.Drawing.Font($F_MAIN, 7.5, [System.Drawing.FontStyle]::Bold)
        $kickerLbl.SetBounds(40, 9, 420, 16)
        $kickerLbl.BackColor = [System.Drawing.Color]::Transparent

        $titleLbl = New-Object System.Windows.Forms.Label
        $titleLbl.Text = $Title
        $titleLbl.ForeColor = $C_INK
        $titleLbl.Font = New-Object System.Drawing.Font($F_TITLE, 14, $script:TitleStyle)
        $titleLbl.SetBounds(38, 24, 620, 28)
        $titleLbl.BackColor = [System.Drawing.Color]::Transparent

        $header.add_Paint({
            param($s, $e)
            try {
                $pen = New-Object System.Drawing.Pen($C_LINE, 1)
                $e.Graphics.DrawLine($pen, 18, $s.Height - 1, $s.Width - 18, $s.Height - 1)
                $pen.Dispose()
            } catch { }
        }.GetNewClosure())

        [void]$header.Controls.Add($gem)
        [void]$header.Controls.Add($kickerLbl)
        [void]$header.Controls.Add($titleLbl)
        # 最后加入并保持最高停靠顺序，确保页头位于旧搜索条/说明条之上。
        [void]$Form.Controls.Add($header)
    }

    $primaryPattern = '搜索|查询|下载选中|打开下载页|确定|保存|开始下载'
    $pending = New-Object System.Collections.Queue
    foreach ($ctl in @($Form.Controls)) { $pending.Enqueue($ctl) }
    while ($pending.Count -gt 0) {
        $ctl = $pending.Dequeue()
        foreach ($child in @($ctl.Controls)) { $pending.Enqueue($child) }

        if ($ctl -is [System.Windows.Forms.ListView]) {
            Format-SecondaryListView ([System.Windows.Forms.ListView]$ctl)
        }
        elseif ($ctl -is [System.Windows.Forms.Button]) {
            $isPrimary = ([string]$ctl.Text -match $primaryPattern)
            Style-SecondaryButton $ctl -Primary:$isPrimary
        }
        elseif ($ctl -is [System.Windows.Forms.TextBox]) {
            $ctl.BackColor = $C_PANEL
            $ctl.ForeColor = $C_INK
            $ctl.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
        }
        elseif ($ctl -is [System.Windows.Forms.ComboBox]) {
            $ctl.BackColor = $C_PANEL_HI
            $ctl.ForeColor = $C_INK
            $ctl.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        }
        elseif ($ctl -is [System.Windows.Forms.CheckBox] -or $ctl -is [System.Windows.Forms.RadioButton]) {
            $ctl.ForeColor = $C_INK
            $ctl.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        }
    }
}

# 软件风格消息框核心：支持 OK / OKCancel / YesNo / YesNoCancel，返回 WinForms DialogResult。
function script:Show-AppDialogCore {
    param(
        [string]$Message,
        [string]$Title = '提示',
        $Owner = $null,
        [string]$Buttons = 'OK',
        [string]$Icon = 'None',
        [int]$Width = 520,
        [int]$Height = 0,
        [string]$Mascot = 'Auto'
    )
    if ($null -eq $Owner) { $Owner = $script:MainForm }

    # 芙兰头像徽章只用于短的信息完成提示；错误、询问、多按钮和长文本仍保持紧凑纯文本布局。
    $mascotImg = $null
    $mascotWanted = $false
    $mascotVisible = $false
    $mascotReserve = 0
    $avatarSize = 118
    $mascotAlpha = 0.20
    if (
        $Mascot -ne 'Off' -and $Height -le 0 -and "$Buttons" -eq 'OK' -and
        "$Icon" -match 'Information|Asterisk' -and
        (([string]$Message).Replace("`r", '').Replace("`n", '').Length -le 140)
    ) {
        try {
            if (-not $script:DialogMascotImageLoaded) {
                $script:DialogMascotImageLoaded = $true
                $mascotPath = Join-Path $ArtDir '装饰\弹窗芙兰_头像.png'
                if (Test-Path -LiteralPath $mascotPath) {
                    $script:DialogMascotImage = Load-ArtFile $mascotPath
                }
            }
            if ($null -ne $script:DialogMascotImage) {
                $mascotImg = $script:DialogMascotImage
                $mascotWanted = $true
                $Width = [Math]::Max($Width, 520)
            }
        } catch {
            $mascotImg = $null
            $mascotWanted = $false
            $mascotReserve = 0
        }
    }

    # 先按文本量决定高度：短提示不留大片空黑，长结果限制最大高度并改滚动。
    $hasStatusIcon = ($Icon -ne 'None')
    $bodyX = if ($hasStatusIcon) { 66 } else { 28 }
    $bodyWidth = $Width - $bodyX - 28 - $mascotReserve
    if ($mascotWanted) { $bodyWidth = [Math]::Min($bodyWidth, 338) }
    $charsPerLine = [Math]::Max(22, [int]($bodyWidth / 15.5))
    $estimatedLines = 0
    foreach ($rawLine in ([string]$Message -split "`r?`n")) {
        $len = $rawLine.Length
        if ($len -le 0) { $estimatedLines += 1 }
        else { $estimatedLines += [Math]::Ceiling($len / $charsPerLine) }
    }
    $textH = [Math]::Min(230, [Math]::Max(38, $estimatedLines * 20 + 8))
    $needScroll = ($estimatedLines * 20 + 8) -gt $textH

    # 窄列后若文本偏高，放弃立绘并按完整宽度重新估算，避免正文被挤成滚动区。
    if ($mascotWanted -and ($needScroll -or $estimatedLines -gt 5)) {
        $mascotWanted = $false
        $mascotImg = $null
        $mascotReserve = 0
        $bodyX = if ($hasStatusIcon) { 66 } else { 28 }
        $bodyWidth = $Width - $bodyX - 28
        $charsPerLine = [Math]::Max(22, [int]($bodyWidth / 15.5))
        $estimatedLines = 0
        foreach ($rawLine in ([string]$Message -split "`r?`n")) {
            $len = $rawLine.Length
            if ($len -le 0) { $estimatedLines += 1 }
            else { $estimatedLines += [Math]::Ceiling($len / $charsPerLine) }
        }
        $textH = [Math]::Min(230, [Math]::Max(38, $estimatedLines * 20 + 8))
        $needScroll = ($estimatedLines * 20 + 8) -gt $textH
    }

    if ($Height -le 0) {
        $footerY = 78 + $textH + 16
        if ($mascotWanted) { $footerY = [Math]::Max($footerY, 172) }
        $Height = $footerY + 58
    }
    else {
        $footerY = $Height - 58
    }

    $mascotW = 0
    $mascotH = 0
    $mascotX = 0
    $mascotY = 0
    if ($mascotWanted -and $null -ne $mascotImg -and $footerY -ge 150) {
        $mascotW = $avatarSize
        $mascotH = $avatarSize
        $mascotX = $Width - $mascotW - 24
        $mascotY = 52
        $mascotVisible = $true
    }

    # 状态色只做小面积晶彩提示；标题和主边框仍保持暖彩金红体系。
    $iconKey = [string]$Icon
    $accentColor = $C_GOLD
    $glyph = '◆'
    if ($iconKey -match 'Error|Stop|Hand') { $accentColor = $C_CRIMSON; $glyph = '×' }
    elseif ($iconKey -match 'Warning|Exclamation') { $accentColor = $C_GOLD; $glyph = '!' }
    elseif ($iconKey -match 'Question') { $accentColor = $C_NEON; $glyph = '?' }
    elseif ($iconKey -match 'Information|Asterisk') { $accentColor = $C_NEON2; $glyph = '✓' }

    # 底部晶枝只放在按钮较少的弹窗；三按钮时横向空间不足，避免和按钮抢视觉。
    $branchImg = $null
    $branchW = 0
    $branchH = 0
    $branchX = 26
    $branchY = 0
    if ($Buttons -notmatch 'YesNoCancel') {
        try {
            if (-not $script:DialogBranchImageLoaded) {
                $script:DialogBranchImageLoaded = $true
                $branchPath = Join-Path $ArtDir '装饰\日志空闲晶枝.png'
                if (Test-Path -LiteralPath $branchPath) {
                    $script:DialogBranchImage = Load-ArtFile $branchPath
                }
            }
            $branchImg = $script:DialogBranchImage
            if ($null -ne $branchImg) {
                $branchW = [Math]::Min(224, [int]($Width * 0.46))
                $branchH = [int]($branchW * $branchImg.Height / $branchImg.Width)
                $branchY = $footerY + [Math]::Max(7, [int]((58 - $branchH) / 2))
            }
        } catch { $branchImg = $null }
    }

    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = $Title
    $dlg.ClientSize = New-Object System.Drawing.Size($Width, $Height)
    $dlg.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
    $dlg.BackColor = $C_PANEL
    $dlg.ForeColor = $C_INK
    $dlg.Font = New-Object System.Drawing.Font($F_MAIN, 9.5)
    $dlg.add_Paint({
        param($sender, $e)
        try {
            $g = $e.Graphics
            $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias

            # 顶部酒红氛围光：只做低透明径向渐变，避免纯色面板过于单薄。
            try {
                $glowPath = New-Object System.Drawing.Drawing2D.GraphicsPath
                $glowPath.AddEllipse(-90, -170, $sender.Width + 180, 250)
                $glowBrush = New-Object System.Drawing.Drawing2D.PathGradientBrush($glowPath)
                $glowBrush.CenterColor = [System.Drawing.Color]::FromArgb(46, $C_DEEP.R, $C_DEEP.G, $C_DEEP.B)
                $glowBrush.SurroundColors = @([System.Drawing.Color]::FromArgb(0, $C_DEEP.R, $C_DEEP.G, $C_DEEP.B))
                $g.FillPath($glowBrush, $glowPath)
                $glowBrush.Dispose()
                $glowPath.Dispose()
            } catch { }

            if ($mascotVisible -and $null -ne $mascotImg -and $mascotW -gt 0) {
                try {
                    $mascotMatrix = New-Object System.Drawing.Imaging.ColorMatrix
                    $mascotMatrix.Matrix33 = [single]$mascotAlpha
                    $mascotAttr = New-Object System.Drawing.Imaging.ImageAttributes
                    $mascotAttr.SetColorMatrix($mascotMatrix)
                    $mascotDest = New-Object System.Drawing.Rectangle($mascotX, $mascotY, $mascotW, $mascotH)
                    $g.DrawImage(
                        $mascotImg, $mascotDest,
                        0, 0, $mascotImg.Width, $mascotImg.Height,
                        [System.Drawing.GraphicsUnit]::Pixel, $mascotAttr)
                    $mascotAttr.Dispose()
                } catch { }
            }

            $outerPen = New-Object System.Drawing.Pen($C_LINE, 1)
            $g.DrawRectangle($outerPen, 0, 0, $sender.Width - 1, $sender.Height - 1)
            $outerPen.Dispose()

            $goldPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(118, $C_GOLD.R, $C_GOLD.G, $C_GOLD.B), 1)
            $g.DrawLine($goldPen, 18, 1, [Math]::Min(118, $sender.Width - 18), 1)
            $goldPen.Dispose()

            $sepPen = New-Object System.Drawing.Pen($C_LINE, 1)
            $g.DrawLine($sepPen, 24, 62, $sender.Width - 24, 62)
            $g.DrawLine($sepPen, 24, $footerY, $sender.Width - 24, $footerY)
            $sepPen.Dispose()

            $diamondBrush = New-Object System.Drawing.SolidBrush($C_GOLD)
            $points = @(
                (New-Object System.Drawing.PointF(25, 20)),
                (New-Object System.Drawing.PointF(30, 25)),
                (New-Object System.Drawing.PointF(25, 30)),
                (New-Object System.Drawing.PointF(20, 25))
            )
            $g.FillPolygon($diamondBrush, $points)
            $diamondBrush.Dispose()

            if ($null -ne $branchImg -and $branchW -gt 0 -and $branchH -gt 0) {
                $alpha = New-Object System.Drawing.Imaging.ColorMatrix
                $alpha.Matrix33 = 0.30
                $imageAttr = New-Object System.Drawing.Imaging.ImageAttributes
                $imageAttr.SetColorMatrix($alpha)
                $destRect = New-Object System.Drawing.Rectangle($branchX, $branchY, $branchW, $branchH)
                $g.DrawImage(
                    $branchImg, $destRect,
                    0, 0, $branchImg.Width, $branchImg.Height,
                    [System.Drawing.GraphicsUnit]::Pixel, $imageAttr)
                $imageAttr.Dispose()
            }

        } catch { }
    }.GetNewClosure())

    $lblKicker = New-Object System.Windows.Forms.Label
    $lblKicker.Text = 'SCARLET WEBWAY'
    $lblKicker.ForeColor = $C_GOLD
    $lblKicker.Font = New-Object System.Drawing.Font($F_MAIN, 7.5, [System.Drawing.FontStyle]::Bold)
    $lblKicker.AutoSize = $true
    $lblKicker.Location = New-Object System.Drawing.Point(42, 12)
    $lblKicker.BackColor = [System.Drawing.Color]::Transparent
    [void]$dlg.Controls.Add($lblKicker)

    $lblTitle = New-Object System.Windows.Forms.Label
    $lblTitle.Text = $Title
    $lblTitle.Font = New-Object System.Drawing.Font($F_TITLE, 13, $script:TitleStyle)
    $lblTitle.ForeColor = $C_WHITE
    $lblTitle.AutoSize = $true
    $lblTitle.Location = New-Object System.Drawing.Point(40, 27)
    $lblTitle.BackColor = [System.Drawing.Color]::Transparent
    [void]$dlg.Controls.Add($lblTitle)

    if ($hasStatusIcon) {
        $badge = New-Object System.Windows.Forms.Panel
        $badge.SetBounds(24, 76, 30, 30)
        $badge.BackColor = [System.Drawing.Color]::Transparent
        $badge.add_Paint({
            param($s, $e)
            try {
                $g = $e.Graphics
                $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
                $bgBrush = New-Object System.Drawing.SolidBrush($C_DARK_BTN)
                $g.FillRectangle($bgBrush, 0, 0, $s.Width - 1, $s.Height - 1)
                $bgBrush.Dispose()

                $borderPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(150, $accentColor.R, $accentColor.G, $accentColor.B), 1)
                $g.DrawRectangle($borderPen, 0, 0, $s.Width - 1, $s.Height - 1)
                $borderPen.Dispose()

                $glyphRect = New-Object System.Drawing.Rectangle(0, 0, $s.Width, $s.Height)
                [System.Windows.Forms.TextRenderer]::DrawText(
                    $g, $glyph, $s.Font, $glyphRect,
                    $accentColor,
                    [System.Windows.Forms.TextFormatFlags]::HorizontalCenter -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter)
            } catch { }
        }.GetNewClosure())
        $badge.Font = New-Object System.Drawing.Font($F_TITLE, 11, [System.Drawing.FontStyle]::Bold)
        [void]$dlg.Controls.Add($badge)
    }

    $txtY = 78
    $txtBoxH = $textH
    if ($mascotVisible) {
        $contentH = [Math]::Max($textH, $footerY - 74)
        $txtY = 66 + [int][Math]::Max(0, ($contentH - $textH) / 2)
    }

    if ($mascotVisible) {
        # 短提示用透明 Label，让低透明角色叠层位于文字下方；长文本仍走可滚动 TextBox。
        $txtMsg = New-Object System.Windows.Forms.Label
        $txtMsg.Text = [string]$Message
        $txtMsg.ForeColor = $C_INK
        $txtMsg.BackColor = [System.Drawing.Color]::Transparent
        $txtMsg.Location = New-Object System.Drawing.Point($bodyX, $txtY)
        $txtMsg.Size = New-Object System.Drawing.Size($bodyWidth, $txtBoxH)
        $txtMsg.TextAlign = [System.Drawing.ContentAlignment]::TopLeft
        $txtMsg.UseMnemonic = $false
        [void]$dlg.Controls.Add($txtMsg)
    }
    else {
        # 用只读 TextBox：长报错/检测结果可滚动、可选中复制，比 Label 更适合替换系统 MessageBox。
        # 短消息不常驻滚动条；行数估算和高度已在建窗前完成。
        $txtMsg = New-Object System.Windows.Forms.TextBox
        $txtMsg.Multiline = $true
        $txtMsg.ReadOnly = $true
        $txtMsg.BorderStyle = [System.Windows.Forms.BorderStyle]::None
        $txtMsg.BackColor = $C_PANEL
        $txtMsg.ForeColor = $C_INK
        $txtMsg.ScrollBars = if ($needScroll) { [System.Windows.Forms.ScrollBars]::Vertical } else { [System.Windows.Forms.ScrollBars]::None }
        $txtMsg.Text = [string]$Message
        $txtMsg.SelectionStart = 0
        $txtMsg.SelectionLength = 0
        $txtMsg.TabStop = $false
        $txtMsg.Location = New-Object System.Drawing.Point($bodyX, $txtY)
        $txtMsg.Size = New-Object System.Drawing.Size($bodyWidth, $txtBoxH)
        [void]$dlg.Controls.Add($txtMsg)
    }

    # 必须强制数组化：单个哈希表分支会被 switch 展开，$defs.Count 会变成哈希表键数量。
    $defs = @(switch -Regex ($Buttons) {
        'YesNoCancel' {
            @(
                @{ Text = '是'; Result = [System.Windows.Forms.DialogResult]::Yes; Primary = $true },
                @{ Text = '否'; Result = [System.Windows.Forms.DialogResult]::No; Primary = $false },
                @{ Text = '取消'; Result = [System.Windows.Forms.DialogResult]::Cancel; Primary = $false }
            )
        }
        'YesNo' {
            @(
                @{ Text = '是'; Result = [System.Windows.Forms.DialogResult]::Yes; Primary = $true },
                @{ Text = '否'; Result = [System.Windows.Forms.DialogResult]::No; Primary = $false }
            )
        }
        'OKCancel' {
            @(
                @{ Text = '确定'; Result = [System.Windows.Forms.DialogResult]::OK; Primary = $true },
                @{ Text = '取消'; Result = [System.Windows.Forms.DialogResult]::Cancel; Primary = $false }
            )
        }
        default {
            @(
                @{ Text = '知道了'; Result = [System.Windows.Forms.DialogResult]::OK; Primary = $true }
            )
        }
    })

    $btnW = 112
    $gap = 10
    $btnH = 34
    $x = $Width - 24 - ($defs.Count * $btnW + [Math]::Max(0, $defs.Count - 1) * $gap)
    $y = $footerY + 12
    $primaryBtn = $null
    $cancelBtn = $null
    foreach ($def in $defs) {
        $b = New-Object System.Windows.Forms.Button
        $b.Text = $def.Text
        $b.Size = New-Object System.Drawing.Size($btnW, $btnH)
        $b.Location = New-Object System.Drawing.Point($x, $y)
        $b.FlatStyle = 'Flat'
        $b.FlatAppearance.BorderSize = 1
        $b.Font = New-Object System.Drawing.Font($F_MAIN, 9.25)
        $b.Cursor = [System.Windows.Forms.Cursors]::Hand
        $b.DialogResult = $def.Result
        if ($def.Primary) {
            $b.BackColor = $C_DEEP
            $b.ForeColor = $C_WHITE
            $b.FlatAppearance.BorderColor = $C_GOLD
            $b.FlatAppearance.MouseOverBackColor = $C_CRIMSON
            $b.FlatAppearance.MouseDownBackColor = $C_DEEP
        }
        else {
            $b.BackColor = $C_DARK_BTN
            $b.ForeColor = $C_INK
            $b.FlatAppearance.BorderColor = $C_LINE
            $b.FlatAppearance.MouseOverBackColor = $C_PANEL_HI
            $b.FlatAppearance.MouseDownBackColor = $C_PANEL
        }
        [void]$dlg.Controls.Add($b)
        if ($def.Primary) { $primaryBtn = $b }
        if ($def.Result -eq [System.Windows.Forms.DialogResult]::No -or $def.Result -eq [System.Windows.Forms.DialogResult]::Cancel) { $cancelBtn = $b }
        $x += $btnW + $gap
    }
    if ($null -ne $primaryBtn) {
        $dlg.AcceptButton = $primaryBtn
        if ($null -eq $cancelBtn) { $dlg.CancelButton = $primaryBtn }
    }
    if ($null -ne $cancelBtn) { $dlg.CancelButton = $cancelBtn }
    if ($null -ne $primaryBtn) { $dlg.ActiveControl = $primaryBtn }

    $result = Show-AppDialog $dlg $Owner -CenterInWorkspace
    $dlg.Dispose()
    if ($null -eq $result) { return [System.Windows.Forms.DialogResult]::Cancel }
    return [System.Windows.Forms.DialogResult]$result
}

# 短提示使用较窄宽度，高度仍由正文行数自动计算。
function script:Show-AppMessage {
    param(
        [string]$Message,
        [string]$Title = '提示',
        $Owner = $null,
        [int]$Width = 480
    )
    return Show-AppDialogCore -Message $Message -Title $Title -Owner $Owner -Buttons 'OK' -Icon 'Information' -Width $Width
}

# 兼容旧 MessageBox.Show 位置参数：自动识别 owner / 文本 / 标题 / 按钮 / 图标。
# 旧代码以 Show-X($a,$b) 方式调用时，PowerShell 会把整组参数作为一个数组传入，这里统一拍平。
function script:Show-AppMessageBox {
    param([Parameter(ValueFromRemainingArguments = $true)]$CallArgs)

    $flat = New-Object System.Collections.Generic.List[object]
    foreach ($item in @($CallArgs)) {
        if ($item -is [System.Collections.IList] -and -not ($item -is [string])) {
            foreach ($sub in $item) { [void]$flat.Add($sub) }
        } else {
            [void]$flat.Add($item)
        }
    }

    $owner = $null
    $message = ''
    $title = '提示'
    $buttons = 'OK'
    $icon = 'None'
    $n = $flat.Count

    if ($n -gt 0 -and $flat[0] -is [System.Windows.Forms.IWin32Window]) {
        $owner = $flat[0]
        if ($n -ge 2) { $message = [string]$flat[1] }
        if ($n -ge 3) { $title = [string]$flat[2] }
        if ($n -ge 4) { $buttons = [string]$flat[3] }
        if ($n -ge 5) { $icon = [string]$flat[4] }
    } else {
        if ($n -ge 1) { $message = [string]$flat[0] }
        if ($n -ge 2) { $title = [string]$flat[1] }
        if ($n -ge 3) { $buttons = [string]$flat[2] }
        if ($n -ge 4) { $icon = [string]$flat[3] }
    }

    return Show-AppDialogCore -Message $message -Title $title -Owner $owner -Buttons $buttons -Icon $icon
}

# 译文对照入口统一兜底：抽取成功但建页失败时，不能表现成“点了没反应”。
function script:Open-ComparePageSafe {
    param(
        [string]$Title,
        [string]$Engine,
        $Orig,
        $Trans,
        [string]$SrcFile
    )
    try {
        Show-Compare $Title $Engine $Orig $Trans $SrcFile
    } catch {
        try { Write-DiagFile ("打开译文对照失败：" + ($_ | Out-String)) } catch { }
        try {
            Show-AppMessage ("译文对照页打开失败：`n" + $_.Exception.Message) "译文对照" $script:MainForm
        } catch { }
    }
}

# 命令行参数转义：含空格 / 引号 / 中文的参数整体包双引号，内部反斜杠与双引号转义
function script:Escape-CmdArg([string]$a) {
    if ($null -eq $a) { return '""' }
    $s = $a.Replace('\', '\\').Replace('"', '\"')
    return '"' + $s + '"'
}

# 后端调用失败/超时落盘：便于远程定位（命令行、退出码、超时标记、stdout 尾部与 stderr）
function script:Write-PyCallLog([string]$argLine, $exitCode, [bool]$timedOut, [string]$out, [string]$err, [string]$fatal) {
    try {
        $dir = Join-Path $OutDir '后端错误日志'
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $file = Join-Path $dir ("pycall_" + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.txt')
        $tail = if ($null -ne $out -and $out.Length -gt 1500) { $out.Substring($out.Length - 1500) } else { $out }
        $body = @(
            "时间: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')",
            "退出码: $exitCode",
            "超时中断: $timedOut",
            "命令: $script:PyExe $argLine",
            "--- stdout(尾部) ---", $tail,
            "--- stderr ---", $err,
            "--- 启动异常 ---", $fatal
        ) -join "`r`n"
        $body | Out-File -LiteralPath $file -Encoding UTF8
    } catch { }
}

# 异步起 Python 子进程并收集输出。
# 与旧的 `& py ... | Out-String` 不同：这里重定向标准输出/错误、异步读取，
# 等待期间用 [Scarlet.ScarletPump]::Drain() 排空已排队消息，窗口可拖动、按钮可响应，
# 不会整段冻结；输出编码直接按 UTF-8 取，不再依赖控制台代码页。返回合并后的文本。
#
# 为什么不是 Application.DoEvents()：
#   DoEvents 会阻塞等下一条消息才返回，界面里那些靠定时器驱动的动画
#   （跑马灯进度条、呼吸灯）会因此永远等不到自己的定时器回调，
#   表现为进度条卡住不动。这里用 ScarletPump.Drain()，只排空已排队的消息，不阻塞。
function script:Invoke-PythonProcess([string[]]$pyArgs, [int]$TimeoutMs = 120000) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:PyExe
    $argLine = (($pyArgs | ForEach-Object { script:Escape-CmdArg ([string]$_) }) -join ' ')
    $psi.Arguments = $argLine
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $psi.StandardOutputEncoding = $utf8
    $psi.StandardErrorEncoding = $utf8

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    $outTask = $null
    $errTask = $null
    $timedOut = $false
    $exitCode = $null
    $fatal = $null
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        [void]$proc.Start()
        # 异步读取输出：不能挂 OutputDataReceived 事件——回调在 ThreadPool 线程触发，
        # 那里没有 PowerShell Runspace，脚本块委托会直接抛异常。用 ReadToEndAsync 拿任务，
        # 主线程轮询 HasExited，完成后在主线程取结果。
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        while (-not $proc.HasExited) {
            [Scarlet.ScarletPump]::Drain()
            Start-Sleep -Milliseconds 120
            if ($sw.ElapsedMilliseconds -gt $TimeoutMs) {
                $timedOut = $true
                try { $proc.Kill() } catch { Write-DiagFile ("后端 kill 失败: " + $_.Exception.Message) }
                break
            }
        }
        $proc.WaitForExit()
        try { $exitCode = $proc.ExitCode } catch { }
    } catch {
        $fatal = $_.Exception.Message
    } finally {
        try { $proc.Close() } catch { }
    }

    $out = ''; $err = ''
    try { if ($null -ne $outTask) { $out = $outTask.Result } } catch { }
    try { if ($null -ne $errTask) { $err = $errTask.Result } } catch { }
    # 后端耗时写诊断日志：检索慢或卡住时能对上时间线（原来只有失败才留后端错误日志）
    try {
        $flag = if ($timedOut) { '超时中断' } elseif ($null -ne $exitCode -and $exitCode -ne 0) { "退出码$exitCode" } else { '正常' }
        Write-DiagFile ("后端 {0} {1:N1}s {2}" -f $flag, ($sw.Elapsed.TotalSeconds), $argLine)
    } catch { }

    $failed = $timedOut -or ($null -ne $fatal) -or ($null -ne $exitCode -and $exitCode -ne 0) -or ($null -ne $out -and $out -match 'Traceback|SyntaxError')
    if ($failed) {
        script:Write-PyCallLog $argLine $exitCode $timedOut $out $err $fatal
    }
    if ($timedOut) {
        return "（后端超时未响应，已中断：超过 $([math]::Round($TimeoutMs / 1000)) 秒）"
    }
    return ($out + "`n" + $err)
}

# ---- 检索结果本地缓存 ----
# 纯查询类命令（找游戏 / 同厂下载 / GGBases / 补丁候选）把结果 tsv 路径 + 时间戳记到缓存目录；
# 指纹命中且未过 TTL 时直接复用已有 tsv，不再起 Python 进程。动作类（下载/导入导出/配置写）不进缓存。
$script:QueryCacheDir = Join-Path $OutDir '查询缓存'
$script:QueryCacheTtlSec = 6 * 3600

function script:Get-CacheFingerprint([string[]]$parts) {
    $raw = ($parts | ForEach-Object { [string]$_ }) -join '|'
    $md5 = [System.Security.Cryptography.MD5]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($raw)
        $hash = ($md5.ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') }) -join ''
        return $hash.Substring(0, 12)
    } finally { $md5.Dispose() }
}

# 命中返回结果 tsv 路径，未命中/过期/文件丢失返回 $null
function script:Get-QueryCache([string]$fingerprint) {
    try {
        $jf = Join-Path $script:QueryCacheDir ($fingerprint + '.json')
        if (-not (Test-Path -LiteralPath $jf)) { return $null }
        $data = Get-Content -LiteralPath $jf -Raw -Encoding UTF8 | ConvertFrom-Json
        $age = ([DateTime]::Now - [DateTimeOffset]::FromUnixTimeSeconds([long]$data.ts).LocalDateTime).TotalSeconds
        if ($age -gt $script:QueryCacheTtlSec) { return $null }
        if (-not (Test-Path -LiteralPath ([string]$data.tsv))) { return $null }
        return [string]$data.tsv
    } catch { return $null }
}

function script:Set-QueryCache([string]$fingerprint, [string]$tsvPath) {
    try {
        if (-not (Test-Path -LiteralPath $script:QueryCacheDir)) {
            New-Item -ItemType Directory -Path $script:QueryCacheDir -Force | Out-Null
        }
        $jf = Join-Path $script:QueryCacheDir ($fingerprint + '.json')
        @{ ts = [int][DateTimeOffset]::Now.ToUnixTimeSeconds(); tsv = $tsvPath } |
            ConvertTo-Json | Out-File -LiteralPath $jf -Encoding UTF8
    } catch { }
}

# ---- UI 风格（布局：立绘 / 简洁）----
# 以后加风格就往 $script:UiStyles 里加一项，切换按钮会跟着变长
$script:UiStyles = @('立绘', '简洁')
$script:UiStyle = '立绘'

# ---- 皮肤主题（霓虹 / 暖彩 / 东方）；默认进原版东方，霓虹、暖彩为附加版 ----
$script:ThemeNames = @('霓虹', '暖彩', '东方')
$script:Theme = '东方'
$script:LogVerbose = $false

$script:UiCfgFile = Join-Path $RootDir '界面配置.json'
if (Test-Path -LiteralPath $script:UiCfgFile) {
    try {
        $ucfg = Get-Content -LiteralPath $script:UiCfgFile -Raw -Encoding UTF8 | ConvertFrom-Json
        $sv = [string]$ucfg.UiStyle
        if ($sv -and ($script:UiStyles -contains $sv)) { $script:UiStyle = $sv }
        $tv = [string]$ucfg.Theme
        if ($tv -and ($script:ThemeNames -contains $tv)) { $script:Theme = $tv }
        if ($null -ne $ucfg.PSObject.Properties['LogVerbose']) { $script:LogVerbose = [bool]$ucfg.LogVerbose }
    } catch { }
}
function Save-UiStyle {
    try {
        $o = [ordered]@{
            UiStyle = [string]$script:UiStyle
            Theme = [string]$script:Theme
            LogVerbose = [bool]$script:LogVerbose
        }
        ($o | ConvertTo-Json) | Set-Content -LiteralPath $script:UiCfgFile -Encoding UTF8
    } catch { }
}

# ---- 立绘版本 ----
# 1 = 版本1：坐标归一化之前（428x405 素材，固定 24 pad、硬编码锚点 214,200）
# 2 = 版本2：未改母版整身（856x810，无翼_母版 目录，自带表情层/翼帧）
# 3 = 版本3：组件化光头底座 + v5/v6/后梳发件（856x810，无翼 目录）
# 当前版本记在 立绘版本.txt；界面左下的「人物」下拉选版本（写文件 + 运行中整套热换）
$script:VerFile = Join-Path $RootDir "立绘版本.txt"
$ArtVer = 2
if (Test-Path -LiteralPath $script:VerFile) {
    $vt = ""
    try { $vt = ([IO.File]::ReadAllText($script:VerFile, [Text.Encoding]::UTF8)).Trim() } catch { }
    if ($vt -match '^[123]$') { $ArtVer = [int]$vt }
}

# 自绘控件（立体按键 / 细线进度条 / 立绘位）
$CtrlCs = Join-Path $RootDir "界面\美化控件.cs"
Add-Type -Path $CtrlCs -ReferencedAssemblies System.Windows.Forms, System.Drawing
Add-Type -Path (Join-Path $RootDir "界面\标题栏暗色.cs") -ReferencedAssemblies System.Windows.Forms, System.Drawing
Add-Type -Path (Join-Path $RootDir "界面\窗口无框.cs") -ReferencedAssemblies System.Windows.Forms, System.Drawing

# ---------------- UI 素材：图标字体 + 文字字体 ----------------
# 素材缺失时静默降级：图标回落到原手绘形状，字体回落到系统字体，程序照常启动
$UIRoot = Join-Path $RootDir "界面素材\UI资源"
$script:FamIcon = $null
$script:FamText = $null
$script:FamHeavy = $null
$script:IconCp  = @{}
try {
    $ttf = Join-Path $UIRoot "图标\lucide\lucide.ttf"
    $cps = Join-Path $UIRoot "图标\lucide\codepoints.json"
    if ((Test-Path -LiteralPath $ttf) -and (Test-Path -LiteralPath $cps)) {
        $script:IconPf = New-Object System.Drawing.Text.PrivateFontCollection
        $script:IconPf.AddFontFile($ttf)
        $script:FamIcon = $script:IconPf.Families[0]
        $cpObj = Get-Content -LiteralPath $cps -Raw | ConvertFrom-Json
        foreach ($p in $cpObj.PSObject.Properties) { $script:IconCp[$p.Name] = [int]$p.Value }
    }
} catch { }
try {
    $fdir = Join-Path $UIRoot "字体"
    $regOtf = Join-Path $fdir "AlibabaPuHuiTi-3-55-Regular.otf"
    $bldOtf = Join-Path $fdir "AlibabaPuHuiTi-3-85-Bold.otf"
    if (Test-Path -LiteralPath $regOtf) {
        $script:TextPf = New-Object System.Drawing.Text.PrivateFontCollection
        Get-ChildItem -LiteralPath $fdir -Filter *.otf -ErrorAction SilentlyContinue | ForEach-Object {
            try { $script:TextPf.AddFontFile($_.FullName) } catch { }
        }
        $script:FamText = $script:TextPf.Families[0]   # 该家族 Regular=55，Bold=85
        # 95 ExtraBold 必须单开一个集合：GDI+ 按家族名全局去重，混在一起会被 55 吞掉字形
        $hev = Join-Path $fdir "AlibabaPuHuiTi-3-95-ExtraBold.otf"
        if (Test-Path -LiteralPath $hev) {
            $script:PfHeavy = New-Object System.Drawing.Text.PrivateFontCollection
            try { $script:PfHeavy.AddFontFile($hev); $script:FamHeavy = $script:PfHeavy.Families[0] } catch { }
        }
    }
} catch { }

# 取图标字形：名称 -> 单字符；不存在则返回空串（按钮回落手绘图标）
function Ig([string]$name) {
    if ($script:IconCp.ContainsKey($name)) { return [string][char]$script:IconCp[$name] }
    return ""
}

function Set-BtnIcon($btn, [string]$name) {
    if ($null -eq $btn) { return }
    if ($null -ne $script:FamIcon) {
        $g = Ig $name
        if ($g.Length -gt 0) {
            $btn.IconFamily = $script:FamIcon
            $btn.IconGlyph  = $g
            $btn.Icon       = [Scarlet.BtnIcon]::None
        }
    }
    if ($null -ne $script:FamText) { $btn.TextFamily = $script:FamText }
}

# ---- DPI：声明 Per-Monitor V2，按物理像素渲染，125%/150% 缩放下不再发糊 ----
[void][Scarlet.Native]::DpiAware()
$dpiSc = [Scarlet.Native]::GetDpi() / 96.0
if ($dpiSc -lt 1) { $dpiSc = 1 }
$wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$guard = 0
while ($dpiSc -gt 1 -and (((824 * $dpiSc) + 40) -gt $wa.Height -or (1240 * $dpiSc) -gt $wa.Width) -and $guard -lt 20) {
    $dpiSc = [math]::Round($dpiSc - 0.04, 2); $guard++
}
$script:SC = $dpiSc
function S([double]$v) { return [int][math]::Round($v * $script:SC) }

. (Join-Path $RootDir "界面\加载任务.ps1")
$tasks = @(Get-TaskList -TaskDir $TaskDir)

# 记住上次用的根目录（存 输出\界面配置.json）
$CfgPath = Join-Path $OutDir "界面配置.json"
if (Test-Path -LiteralPath $CfgPath) {
    try {
        $cfg = Get-Content -LiteralPath $CfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($cfg.Root -and (Test-Path -LiteralPath $cfg.Root)) { $Root = $cfg.Root }
    } catch { }
}

# ---------------- 配色（两套皮肤主题，全界面唯一色源）----------------
# 键对应下面的 $C_* 变量；切主题只需换 $script:Theme 再调 Apply-Theme
$script:Themes = @{
    '霓虹' = [ordered]@{
        BG=17,15,27;   RAIL=23,20,37;  LOG=14,13,23;   PANEL=31,27,49;  PANEL_HI=39,33,61
        WHITE=237,233,245; CRIMSON=214,76,104; DEEP=100,34,56; GOLD=226,188,112
        NEON=176,120,188;  NEON2=122,184,190;  INK=233,231,246; GREY=159,153,183
        LINE=58,52,86;      DARK_BTN=30,27,46
    }
    '暖彩' = [ordered]@{
        BG=36,27,40;   RAIL=30,22,34;  LOG=25,19,29;   PANEL=44,33,48;  PANEL_HI=54,41,58
        WHITE=249,241,239; CRIMSON=230,42,64;  DEEP=128,30,48;  GOLD=240,196,112
        NEON=178,118,192;  NEON2=152,192,188;  INK=237,229,235; GREY=170,158,174
        LINE=88,70,94;      DARK_BTN=42,31,46
    }
    '东方' = [ordered]@{
        BG=13,13,17;   RAIL=19,19,24;  LOG=15,15,20;   PANEL=24,24,30;  PANEL_HI=26,26,33
        WHITE=232,226,214; CRIMSON=176,23,34;  DEEP=122,14,24;  GOLD=212,175,90
        NEON=176,23,34;    NEON2=84,150,158;  INK=232,234,241; GREY=146,152,164
        LINE=42,42,52;      DARK_BTN=32,33,40
    }
}
function Apply-Theme {
    $t = $script:Themes[$script:Theme]
    foreach ($k in $t.Keys) {
        $rgb = $t[$k]
        $col = [System.Drawing.Color]::FromArgb([int]$rgb[0], [int]$rgb[1], [int]$rgb[2])
        Set-Variable -Name ("C_" + $k) -Value $col -Scope Script
    }
    Sync-CsTheme
}

# C# 控件内部色（边线/圆点/进度条/菜单/气泡）两套显式值，注入 Scarlet.ThemePalette 静态容器
function Mix-Color($a, $b, [double]$t) {
    # 两个主题色之间取中间调：滑块常态色靠它——比轨道亮，又不像正文灰那么抢眼
    [System.Drawing.Color]::FromArgb(
        [int][Math]::Round($a.R + ($b.R - $a.R) * $t),
        [int][Math]::Round($a.G + ($b.G - $a.G) * $t),
        [int][Math]::Round($a.B + ($b.B - $a.B) * $t))
}
function Sync-CsTheme {
    if ($script:Theme -eq '东方') {
        $pal = [ordered]@{
            ParentFallback=12,12,16;  EdgeFrame=88,90,104;  EdgeDefault=74,76,90
            EdgeActive=200,60,70;    EdgeHover=104,106,122; ActiveDot=226,76,90
            DisabledIndex=110,112,120
            ProgTrack=26,29,34;      ProgBorder=52,57,65;  ProgFill=200,32,42; ProgHighlight=245,100,100
            MenuSel=46,47,58;        MenuBorder=62,63,78;  MenuBg=26,26,33;  MenuSep=52,53,66
            MenuBar=212,175,90;      MenuSelText=244,220,158; MenuText=226,230,240; MenuSelBg=50,42,30
            BadgeBg=19,13,16;        BadgeText=240,240,235; BadgeAccent=200,32,42
            DecorStar=212,175,90;    DecorGem=84,150,158;  DecorAccent=176,23,34
            MetalEdgeLo=74,76,90;    MetalHiLine=230,230,220
            ScrollRail=62,64,76;     ScrollThumb=132,134,148; ScrollThumbHot=176,178,190
            ScrollThumbAct=212,175,90; ScrollArrow=140,142,158; ScrollArrowHot=212,175,90
            FieldBg=26,26,33;        FieldText=226,230,240; FieldEdge=42,42,52
            PopupBg=24,24,30;        PopupText=226,230,240; PopupHotBg=46,47,58; PopupAccent=212,175,90
        }
    } else {
        $pal = [ordered]@{
            ParentFallback=$C_BG;    EdgeFrame=$C_LINE;    EdgeDefault=$C_LINE
            EdgeActive=$C_CRIMSON;   EdgeHover=$C_GREY;    ActiveDot=$C_CRIMSON
            DisabledIndex=$C_GREY
            ProgTrack=$C_LOG;        ProgBorder=$C_LINE;   ProgFill=$C_NEON;  ProgHighlight=$C_NEON2
            MenuSel=$C_PANEL_HI;     MenuBorder=$C_LINE;   MenuBg=$C_PANEL;  MenuSep=$C_LINE
            MenuBar=$C_NEON;         MenuSelText=$C_GOLD;  MenuText=$C_INK;  MenuSelBg=$C_PANEL_HI
            BadgeBg=$C_DEEP;         BadgeText=$C_WHITE;   BadgeAccent=$C_NEON
            DecorStar=$C_GOLD;       DecorGem=$C_NEON2;   DecorAccent=$C_CRIMSON
            MetalEdgeLo=$C_LINE;     MetalHiLine=255,243,226
            ScrollRail=$C_LINE;      ScrollThumb=(Mix-Color $C_LINE $C_GREY 0.55)
            ScrollThumbHot=$C_GREY;  ScrollThumbAct=$C_GOLD
            ScrollArrow=(Mix-Color $C_LINE $C_GREY 0.7);  ScrollArrowHot=$C_GOLD
            FieldBg=$C_PANEL_HI;     FieldText=$C_INK;     FieldEdge=$C_LINE
            PopupBg=$C_PANEL;        PopupText=$C_INK;     PopupHotBg=$C_PANEL_HI; PopupAccent=$C_GOLD
        }
    }
    foreach ($k in $pal.Keys) {
        $v = $pal[$k]
        if ($v -is [System.Drawing.Color]) { $col = $v }
        else { $col = [System.Drawing.Color]::FromArgb([int]$v[0], [int]$v[1], [int]$v[2]) }
        [Scarlet.ThemePalette]::$k = $col
    }
    [Scarlet.ThemePalette]::IsNeon = ($script:Theme -ne '东方')
}
Apply-Theme

$fontsInstalled = @([System.Drawing.Text.InstalledFontCollection]::new().Families | ForEach-Object { $_.Name })
function Pick-Font([string[]]$names, [string]$fallback) {
    foreach ($n in $names) { if ($fontsInstalled -contains $n) { return $n } }
    return $fallback
}
$F_NUM   = Pick-Font @('Impact', '微软雅黑') '微软雅黑'
# 自己有字库就直接用：55 走正文，95 走标题（95 本身已是 ExtraBold，不再叠 Bold）
if ($null -ne $script:FamText) {
    $F_MAIN  = $script:FamText
    $F_TITLE = if ($null -ne $script:FamHeavy) { $script:FamHeavy } else { $script:FamText }
    $script:TitleStyle = if ($null -ne $script:FamHeavy) { [System.Drawing.FontStyle]::Regular } else { [System.Drawing.FontStyle]::Bold }
} else {
    $F_TITLE = Pick-Font @('字魂大黑 黑体', '思源黑体', '微软雅黑') '微软雅黑'
    $F_MAIN  = Pick-Font @('思源黑体', '微软雅黑') '微软雅黑'
    $script:TitleStyle = [System.Drawing.FontStyle]::Bold
}

# ---------------- 状态 ----------------
$script:proc      = $null
$script:logFile   = $null
$script:curTask   = $null
$script:gameForm  = $null
$script:siteEmbedForm = $null
$script:SitesClosing = $false
$script:readPos   = 0
$script:startTime = $null
$script:running   = $false
$script:tasks     = $tasks
$script:btnMap    = @{}
$script:pulse     = 0
$script:quoteText = "……都准备好了吗？"   # 立绘台词条内容，随运行状态变
$script:dialogRect = $null               # 侧栏底部台词/提示卡区域，由 Layout-All 计算
$script:slotFocus = $false               # 根目录输入槽焦点态

function Save-Config {
    try {
        [pscustomobject]@{ Root = $txtRoot.Text.Trim() } | ConvertTo-Json -Compress |
            Set-Content -LiteralPath $CfgPath -Encoding UTF8 -ErrorAction SilentlyContinue
    } catch { }
}

# 单实例：重复双击只把已有窗口提到前面，不会再开第二个
# 所有验收参数（-Shot* / -ScanOnce）都要免锁：真人开着主程序时互斥锁已被占着，
# 否则验收进程会在下面 WaitOne(0) 失败后静默 return，什么都不跑也不报错。
if (-not ($SelfTest -or $Shot -or $ShotRunning -or $ShotSimilar -or $ShotSub -or $ShotTag -or $ShotSites -or $ShotGames -or $ShotFind -or $ShotFindUi -or $ShotFindNarrow -or $ShotPatch -or $ShotCompare -or $ScanOnce)) {
    $script:uiMutex = New-Object System.Threading.Mutex($false, "Local\ScarletWebwayUI")
    if (-not $script:uiMutex.WaitOne(0)) {
        try { [Scarlet.Native]::ActivateByTitle("真红网道 / SCARLET WEBWAY") | Out-Null } catch { }
        return
    }
}

# ---------------- 二次元装饰（运行时生成，无外部素材依赖）----------------
# 网点纹理：6×6 图案里一个半透明点，TextureBrush 平铺，比逐点画快一个量级
$script:DotBmp = New-Object System.Drawing.Bitmap -ArgumentList @(6, 6)
$dgx = [System.Drawing.Graphics]::FromImage($script:DotBmp)
$dgx.Clear([System.Drawing.Color]::Transparent)
$dbx = New-Object System.Drawing.SolidBrush -ArgumentList @([System.Drawing.Color]::FromArgb(32, 255, 255, 255))
$dgx.FillRectangle($dbx, 1, 1, 1, 1)
$dgx.Dispose(); $dbx.Dispose()
$script:DotBrush = New-Object System.Drawing.TextureBrush -ArgumentList @($script:DotBmp)
$script:DotBmpSoft = New-Object System.Drawing.Bitmap -ArgumentList @(6, 6)
$dgx2 = [System.Drawing.Graphics]::FromImage($script:DotBmpSoft)
$dgx2.Clear([System.Drawing.Color]::Transparent)
$dbx2 = New-Object System.Drawing.SolidBrush -ArgumentList @([System.Drawing.Color]::FromArgb(22, 255, 255, 255))
$dgx2.FillRectangle($dbx2, 1, 1, 1, 1)
$dgx2.Dispose(); $dbx2.Dispose()
$script:DotBrushSoft = New-Object System.Drawing.TextureBrush -ArgumentList @($script:DotBmpSoft)

# 四角星（东方风菱形星）：两条细长菱形正交叠加
function Draw-Star {
    param($gr, [double]$cx, [double]$cy, [double]$r, $col)
    $br = New-Object System.Drawing.SolidBrush -ArgumentList @($col)
    $w = [double]($r * 0.2)
    $v = @(
        (New-Object System.Drawing.PointF -ArgumentList @($cx, ($cy - $r))),
        (New-Object System.Drawing.PointF -ArgumentList @(($cx + $w), $cy)),
        (New-Object System.Drawing.PointF -ArgumentList @($cx, ($cy + $r))),
        (New-Object System.Drawing.PointF -ArgumentList @(($cx - $w), $cy)))
    $gr.FillPolygon($br, $v)
    $h = @(
        (New-Object System.Drawing.PointF -ArgumentList @(($cx - $r), $cy)),
        (New-Object System.Drawing.PointF -ArgumentList @($cx, ($cy + $w))),
        (New-Object System.Drawing.PointF -ArgumentList @(($cx + $r), $cy)),
        (New-Object System.Drawing.PointF -ArgumentList @($cx, ($cy - $w))))
    $gr.FillPolygon($br, $h)
    $br.Dispose()
}

# 切面宝石（菱形切割 + 左上高光）
function Draw-Gem {
    param($gr, [double]$cx, [double]$cy, [double]$r, $col, $hl)
    $v = @(
        (New-Object System.Drawing.PointF -ArgumentList @($cx, ($cy - $r))),
        (New-Object System.Drawing.PointF -ArgumentList @(($cx + $r), $cy)),
        (New-Object System.Drawing.PointF -ArgumentList @($cx, ($cy + $r))),
        (New-Object System.Drawing.PointF -ArgumentList @(($cx - $r), $cy)))
    $br = New-Object System.Drawing.SolidBrush -ArgumentList @($col)
    $gr.FillPolygon($br, $v); $br.Dispose()
    $h = @($v[0], $v[1], (New-Object System.Drawing.PointF -ArgumentList @($cx, $cy)))
    $bh = New-Object System.Drawing.SolidBrush -ArgumentList @($hl)
    $gr.FillPolygon($bh, $h); $bh.Dispose()
}

# 芙兰水晶七色（红/金/青/绿/紫/蓝）
$script:FlanCrystals = @(
    [System.Drawing.Color]::FromArgb(214, 76, 104),
    [System.Drawing.Color]::FromArgb(226, 188, 112),
    [System.Drawing.Color]::FromArgb(122, 184, 190),
    [System.Drawing.Color]::FromArgb(150, 200, 140),
    [System.Drawing.Color]::FromArgb(176, 120, 188),
    [System.Drawing.Color]::FromArgb(120, 150, 220)
)

# 单颗切面水晶（菱形切割 + 左上高光），高光可配
function Draw-Crystal {
    param($gr, [double]$cx, [double]$cy, [double]$r, $col, $hl)
    if ($null -eq $hl) { $hl = [System.Drawing.Color]::FromArgb(170, 255, 255, 255) }
    $v = @(
        (New-Object System.Drawing.PointF -ArgumentList @($cx, ($cy - $r))),
        (New-Object System.Drawing.PointF -ArgumentList @(($cx + $r), $cy)),
        (New-Object System.Drawing.PointF -ArgumentList @($cx, ($cy + $r))),
        (New-Object System.Drawing.PointF -ArgumentList @(($cx - $r), $cy)))
    $br = New-Object System.Drawing.SolidBrush -ArgumentList @($col)
    $gr.FillPolygon($br, $v); $br.Dispose()
    $hp = @($v[0], $v[1], (New-Object System.Drawing.PointF -ArgumentList @($cx, $cy)))
    $bh = New-Object System.Drawing.SolidBrush -ArgumentList @($hl)
    $gr.FillPolygon($bh, $hp); $bh.Dispose()
}

# 三色水晶簇：左猩红 / 中暖金（主）/ 右青，并排小菱形，作按钮·卡片角饰
function Draw-GemCluster {
    param($gr, [double]$cx, [double]$cy, [double]$sc)
    $red  = [System.Drawing.Color]::FromArgb(214, 76, 104)
    $gold = [System.Drawing.Color]::FromArgb(226, 188, 112)
    $cyan = [System.Drawing.Color]::FromArgb(122, 184, 190)
    $r = 3.0 * $sc
    Draw-Crystal $gr ($cx - 5.2 * $sc) ($cy + 1.2 * $sc) $r $red
    Draw-Crystal $gr $cx ($cy - 1.2 * $sc) ($r + 0.9 * $sc) $gold
    Draw-Crystal $gr ($cx + 5.2 * $sc) ($cy + 1.2 * $sc) $r $cyan
}

# 立绘框两侧七色晶翼呼应：左右各上下两块外张菱形水晶（对应四象限翼），低透明度贴在立绘后
function Draw-WingCrystals {
    param($gr, [double]$bx, [double]$by, [double]$bw, [double]$bh, [double]$sc)
    $spots = @(
        # 左侧（左上 / 左下），贴近框边外张
        @(($bx + $bw * 0.11), ($by + $bh * 0.22), 0, -1),
        @(($bx + $bw * 0.09), ($by + $bh * 0.66), 3, -1),
        # 右侧（右上 / 右下）镜像
        @(($bx + $bw * 0.89), ($by + $bh * 0.22), 1, 1),
        @(($bx + $bw * 0.91), ($by + $bh * 0.66), 4, 1)
    )
    foreach ($s in $spots) {
        $c = $script:FlanCrystals[$s[2]]
        $cc = [System.Drawing.Color]::FromArgb(185, $c.R, $c.G, $c.B)
        Draw-Crystal $gr $s[0] $s[1] (7.5 * $sc) $cc
    }
}

# 功能标识 → 水晶配色（与 C# GemColor 保持一致）
function Get-GemColor {
    param([string]$tag)
    switch ($tag) {
        'search'     { [System.Drawing.Color]::FromArgb(122, 184, 190) }
        'nav'        { [System.Drawing.Color]::FromArgb(122, 184, 190) }
        'extract'    { [System.Drawing.Color]::FromArgb(226, 188, 112) }
        'output'     { [System.Drawing.Color]::FromArgb(226, 188, 112) }
        'skin'       { [System.Drawing.Color]::FromArgb(226, 188, 112) }
        'structure'  { [System.Drawing.Color]::FromArgb(150, 200, 140) }
        'clean'      { [System.Drawing.Color]::FromArgb(150, 200, 140) }
        'test'       { [System.Drawing.Color]::FromArgb(214, 76, 104) }
        'stop'       { [System.Drawing.Color]::FromArgb(214, 76, 104) }
        'accel'      { [System.Drawing.Color]::FromArgb(214, 76, 104) }
        'report'     { [System.Drawing.Color]::FromArgb(176, 120, 188) }
        'site'       { [System.Drawing.Color]::FromArgb(176, 120, 188) }
        default      { [System.Drawing.Color]::FromArgb(159, 153, 183) }
    }
}

# 发光文字：先投影，霓虹下叠一层低透明度辉光，再画正文
function Draw-GlowText {
    param($gr, [string]$text, [double]$x, [double]$y, $font, $brush, $glow, [bool]$neon)
    $sh = [System.Drawing.Color]::FromArgb(130, 0, 0, 0)
    $sbSh = New-Object System.Drawing.SolidBrush $sh
    $gr.DrawString($text, $font, $sbSh, ($x + 1.2), ($y + 1.2))
    $sbSh.Dispose()
    if ($neon) {
        foreach ($o in 2, 1) {
            $sg = [System.Drawing.Color]::FromArgb([int](30 / $o), $glow.R, $glow.G, $glow.B)
            $sbG = New-Object System.Drawing.SolidBrush $sg
            $gr.DrawString($text, $font, $sbG, $x, $y)
            $sbG.Dispose()
        }
    }
    $gr.DrawString($text, $font, $brush, $x, $y)
}

# ---------------- 窗体 ----------------
$form = New-Object System.Windows.Forms.Form
$form.Text = "真红网道 / SCARLET WEBWAY"
$icoPath = Join-Path $RootDir "真红网道.ico"
if (Test-Path -LiteralPath $icoPath) {
    try { $form.Icon = New-Object System.Drawing.Icon($icoPath) } catch { }
}
$form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
$form.ClientSize = New-Object System.Drawing.Size((S 1240), (S 824))
$form.MinimumSize = New-Object System.Drawing.Size((S 1000), (S 700))
$form.StartPosition = "CenterScreen"
$form.Font = New-Object System.Drawing.Font($F_MAIN, 9)
$form.BackColor = $C_BG
$form.ForeColor = $C_INK
$form.add_Paint({
    param($s, $e)

    # $g 必须在这里取：下面三个主题分支（东方斜纹 / 暖彩光晕 / 霓虹渐变）都要用它画背景。
    # 以前漏了这一句，$g 是 $null，于是每次启动首帧 Paint 都会抛
    # 「不能对 Null 值表达式调用方法」，主题背景（渐变 / 光晕 / 网点）整层没画出来。
    # 异常被 WinForms 的 PaintWithErrorHandling 吞掉，界面看着"少了一层背景"，
    # 但日志里每次启动都留一条未处理异常。
    $g = $e.Graphics

    $cw = $form.ClientSize.Width; $ch = $form.ClientSize.Height
    if ($script:Theme -eq '东方') {
        # 旧版：斜向细黑线纹理
        $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(16, 20, 26)), 1
        for ($x = -$ch; $x -lt $cw; $x += 46) {
            $g.DrawLine($pen, $x, 0, $x + $ch, $ch)
        }
        $pen.Dispose()
    } elseif ($script:Theme -eq '暖彩') {
        # 暖彩：深暖紫褐对角渐变 + 暖金/暖紫光晕 + 金/猩红/暖紫散点
        $c1 = [System.Drawing.Color]::FromArgb(46, 34, 50)
        $c2 = [System.Drawing.Color]::FromArgb(30, 22, 34)
        $lg = New-Object System.Drawing.Drawing2D.LinearGradientBrush `
            (New-Object System.Drawing.Point(0, 0)), `
            (New-Object System.Drawing.Point($cw, $ch)), $c1, $c2
        $g.FillRectangle($lg, 0, 0, $cw, $ch)
        $lg.Dispose()
        $g.FillRectangle($script:DotBrushSoft, 0, 0, $cw, $ch)
        # 左上暖金径向光晕
        $e1 = New-Object System.Drawing.Drawing2D.GraphicsPath
        $x1 = -$cw * 0.18; $y1 = -$ch * 0.18; $w1 = $cw * 0.72; $h1 = $ch * 0.72
        $e1.AddEllipse($x1, $y1, $w1, $h1)
        $pg1 = New-Object System.Drawing.Drawing2D.PathGradientBrush($e1)
        $pg1.CenterColor = [System.Drawing.Color]::FromArgb(46, 240, 196, 112)
        $pg1.SurroundColors = @([System.Drawing.Color]::FromArgb(0, 240, 196, 112))
        $g.FillPath($pg1, $e1); $pg1.Dispose(); $e1.Dispose()
        # 右下暖紫径向光晕
        $e2 = New-Object System.Drawing.Drawing2D.GraphicsPath
        $x2 = $cw * 0.45; $y2 = $ch * 0.45; $w2 = $cw * 0.7; $h2 = $ch * 0.7
        $e2.AddEllipse($x2, $y2, $w2, $h2)
        $pg2 = New-Object System.Drawing.Drawing2D.PathGradientBrush($e2)
        $pg2.CenterColor = [System.Drawing.Color]::FromArgb(40, 178, 118, 192)
        $pg2.SurroundColors = @([System.Drawing.Color]::FromArgb(0, 178, 118, 192))
        $g.FillPath($pg2, $e2); $pg2.Dispose(); $e2.Dispose()
        # 散点晶：金 / 猩红 / 暖紫
        $spark = @(
            @(0.08,0.18,3.0), @(0.92,0.12,2.5), @(0.15,0.70,2.5),
            @(0.85,0.78,3.0), @(0.50,0.07,2.0), @(0.30,0.92,2.5),
            @(0.70,0.93,2.0), @(0.95,0.45,2.5)
        )
        $sparkCols = @(
            [System.Drawing.Color]::FromArgb(90, 240, 196, 112),
            [System.Drawing.Color]::FromArgb(90, 230, 42, 64),
            [System.Drawing.Color]::FromArgb(90, 178, 118, 192)
        )
        for ($i = 0; $i -lt $spark.Count; $i++) {
            Draw-Crystal $g ($cw * $spark[$i][0]) ($ch * $spark[$i][1]) $spark[$i][2] $sparkCols[$i % 3]
        }
        # 晶尘：白 / 金 / 暖紫
        $dust = @(
            @(0.12,0.34,1.3), @(0.24,0.12,1.0), @(0.38,0.55,1.4), @(0.46,0.22,1.1),
            @(0.58,0.40,1.2), @(0.66,0.16,1.0), @(0.78,0.34,1.3), @(0.88,0.62,1.1),
            @(0.20,0.82,1.2), @(0.42,0.78,1.0), @(0.60,0.88,1.3), @(0.82,0.86,1.0),
            @(0.06,0.55,1.1), @(0.94,0.28,1.2)
        )
        $dustCols = @(
            [System.Drawing.Color]::FromArgb(120, 249, 241, 239),
            [System.Drawing.Color]::FromArgb(110, 240, 196, 112),
            [System.Drawing.Color]::FromArgb(110, 178, 118, 192)
        )
        for ($i = 0; $i -lt $dust.Count; $i++) {
            $dc = $dust[$i]
            $br = New-Object System.Drawing.SolidBrush $dustCols[$i % 3]
            $g.FillEllipse($br, ($cw * $dc[0] - $dc[2] / 2), ($ch * $dc[1] - $dc[2] / 2), $dc[2], $dc[2])
            $br.Dispose()
        }
    } else {
        # 霓虹：对角暗紫蓝渐变，左上靛蓝 → 右下深紫
        $c1 = [System.Drawing.Color]::FromArgb(26, 22, 44)
        $c2 = [System.Drawing.Color]::FromArgb(14, 13, 24)
        $lg = New-Object System.Drawing.Drawing2D.LinearGradientBrush `
            (New-Object System.Drawing.Point(0, 0)), `
            (New-Object System.Drawing.Point($cw, $ch)), $c1, $c2
        $g.FillRectangle($lg, 0, 0, $cw, $ch)
        $lg.Dispose()
        # 极淡网点颗粒
        $g.FillRectangle($script:DotBrushSoft, 0, 0, $cw, $ch)
        # 左上淡紫径向光晕（魔法少女氛围）
        $e1 = New-Object System.Drawing.Drawing2D.GraphicsPath
        $x1 = -$cw * 0.18; $y1 = -$ch * 0.18; $w1 = $cw * 0.72; $h1 = $ch * 0.72
        $e1.AddEllipse($x1, $y1, $w1, $h1)
        $pg1 = New-Object System.Drawing.Drawing2D.PathGradientBrush($e1)
        $pg1.CenterColor = [System.Drawing.Color]::FromArgb(48, 104, 86, 168)
        $pg1.SurroundColors = @([System.Drawing.Color]::FromArgb(0, 104, 86, 168))
        $g.FillPath($pg1, $e1); $pg1.Dispose(); $e1.Dispose()
        # 右下淡玫金径向光晕
        $e2 = New-Object System.Drawing.Drawing2D.GraphicsPath
        $x2 = $cw * 0.45; $y2 = $ch * 0.45; $w2 = $cw * 0.7; $h2 = $ch * 0.7
        $e2.AddEllipse($x2, $y2, $w2, $h2)
        $pg2 = New-Object System.Drawing.Drawing2D.PathGradientBrush($e2)
        $pg2.CenterColor = [System.Drawing.Color]::FromArgb(34, 122, 64, 104)
        $pg2.SurroundColors = @([System.Drawing.Color]::FromArgb(0, 122, 64, 104))
        $g.FillPath($pg2, $e2); $pg2.Dispose(); $e2.Dispose()
        # 霓虹：稀疏菱形结晶弹幕散点（红/金/紫，固定比例位置避免重绘闪烁）
        $spark = @(
            @(0.08,0.18,3.0), @(0.92,0.12,2.5), @(0.15,0.70,2.5),
            @(0.85,0.78,3.0), @(0.50,0.07,2.0), @(0.30,0.92,2.5),
            @(0.70,0.93,2.0), @(0.95,0.45,2.5)
        )
        $sparkCols = @(
            [System.Drawing.Color]::FromArgb(90, 214, 76, 104),
            [System.Drawing.Color]::FromArgb(80, 226, 188, 112),
            [System.Drawing.Color]::FromArgb(90, 176, 120, 188)
        )
        for ($i = 0; $i -lt $spark.Count; $i++) {
            Draw-Crystal $g ($cw * $spark[$i][0]) ($ch * $spark[$i][1]) $spark[$i][2] $sparkCols[$i % 3]
        }
        # 漂浮晶尘：细小柔光点（白/金/青，低透明度）
        $dust = @(
            @(0.12,0.34,1.3), @(0.24,0.12,1.0), @(0.38,0.55,1.4), @(0.46,0.22,1.1),
            @(0.58,0.40,1.2), @(0.66,0.16,1.0), @(0.78,0.34,1.3), @(0.88,0.62,1.1),
            @(0.20,0.82,1.2), @(0.42,0.78,1.0), @(0.60,0.88,1.3), @(0.82,0.86,1.0),
            @(0.06,0.55,1.1), @(0.94,0.28,1.2)
        )
        $dustCols = @(
            [System.Drawing.Color]::FromArgb(120, 237, 233, 245),
            [System.Drawing.Color]::FromArgb(110, 226, 188, 112),
            [System.Drawing.Color]::FromArgb(110, 122, 184, 190)
        )
        for ($i = 0; $i -lt $dust.Count; $i++) {
            $dc = $dust[$i]
            $br = New-Object System.Drawing.SolidBrush $dustCols[$i % 3]
            $g.FillEllipse($br, ($cw * $dc[0] - $dc[2] / 2), ($ch * $dc[1] - $dc[2] / 2), $dc[2], $dc[2])
            $br.Dispose()
        }
    }
})

# 自绘标题栏（抹掉系统标题栏，客户区顶到窗口边）
$tb = New-Object Scarlet.TitleBar
function Set-TitleBarTheme {
    if ($script:Theme -eq '东方') {
        $tb.Bg      = [System.Drawing.Color]::FromArgb(16, 16, 21)
        $tb.Line    = [System.Drawing.Color]::FromArgb(45, 46, 58)
        $tb.Gold    = [System.Drawing.Color]::FromArgb(212, 175, 90)
        $tb.Ink     = [System.Drawing.Color]::FromArgb(236, 238, 244)
        $tb.Dim     = [System.Drawing.Color]::FromArgb(142, 148, 162)
        $tb.HoverBg = [System.Drawing.Color]::FromArgb(34, 35, 44)
        $tb.CloseHot= [System.Drawing.Color]::FromArgb(176, 34, 42)
        $tb.LogoColors = @(
            [System.Drawing.Color]::FromArgb(84, 150, 158),
            [System.Drawing.Color]::FromArgb(168, 92, 132),
            [System.Drawing.Color]::FromArgb(186, 164, 102),
            [System.Drawing.Color]::FromArgb(112, 158, 108))
    } else {
        $tb.Bg      = $C_RAIL
        $tb.Line    = $C_LINE
        $tb.Gold    = $C_GOLD
        $tb.Ink     = $C_INK
        $tb.Dim     = $C_GREY
        $tb.HoverBg = $C_PANEL_HI
        $tb.CloseHot= $C_CRIMSON
        $tb.LogoColors = if ($script:Theme -eq '暖彩') {
            @(
                [System.Drawing.Color]::FromArgb(230, 42, 64),
                [System.Drawing.Color]::FromArgb(240, 196, 112),
                [System.Drawing.Color]::FromArgb(152, 192, 188),
                [System.Drawing.Color]::FromArgb(178, 118, 192))
        } else {
            @(
                [System.Drawing.Color]::FromArgb(214, 76, 104),
                [System.Drawing.Color]::FromArgb(226, 188, 112),
                [System.Drawing.Color]::FromArgb(122, 184, 190),
                [System.Drawing.Color]::FromArgb(176, 120, 188))
        }
    }
}
Set-TitleBarTheme
$form.Controls.Add($tb)
$tb.BringToFront()

# 顶部：根目录条
$top = New-Object System.Windows.Forms.Panel
$top.Height = (S 54)
$top.BackColor = $C_BG
$form.Controls.Add($top)
$top.add_Paint({
    param($s, $e)
    $g = $e.Graphics
    $p = New-Object System.Drawing.Pen $C_LINE, 1
    $g.DrawLine($p, 0, $top.Height - 1, $top.Width, $top.Height - 1)
    $b = New-Object System.Drawing.SolidBrush $C_CRIMSON
    $g.FillRectangle($b, 0, 0, 3, $top.Height - 1)
    $b2 = New-Object System.Drawing.SolidBrush $C_GOLD
    $g.FillRectangle($b2, 3, 0, 1, $top.Height - 1)
    $b.Dispose(); $b2.Dispose()
    if ($script:Theme -ne '东方') {
        $topStar = if ($script:Theme -eq '暖彩') { [System.Drawing.Color]::FromArgb(170, 240, 196, 112) } else { [System.Drawing.Color]::FromArgb(170, 96, 196, 255) }
        Draw-Star $g (12 * $script:SC) 12 2.5 $topStar
    }

    # ---- 根目录输入槽：切右上角 + 前置图标的 HUD 造型 ----
    if ($null -ne $txtRoot) {
        $sc = $script:SC
        $iw = 34 * $sc
        $rx = $txtRoot.Left - $iw
        $ry = $txtRoot.Top - 5 * $sc
        $rw = $txtRoot.Width + $iw + 14 * $sc
        $rh = $txtRoot.Height + 10 * $sc
        $n = 12 * $sc
        $slot = New-Object System.Drawing.Drawing2D.GraphicsPath
        $slot.AddLine([single]$rx, [single]$ry, [single]($rx + $rw - $n), [single]$ry)
        $slot.AddLine([single]($rx + $rw - $n), [single]$ry, [single]($rx + $rw), [single]($ry + $n))
        $slot.AddLine([single]($rx + $rw), [single]($ry + $n), [single]($rx + $rw), [single]($ry + $rh))
        $slot.AddLine([single]($rx + $rw), [single]($ry + $rh), [single]$rx, [single]($ry + $rh))
        $slot.AddLine([single]$rx, [single]($ry + $rh), [single]$rx, [single]$ry)
        $slot.CloseFigure()
        $isEastSlot = ($script:Theme -eq '东方')
        $sbS = New-Object System.Drawing.SolidBrush $C_PANEL
        $g.FillPath($sbS, $slot)
        $sbS.Dispose()
        $slotEdgeOn  = if ($isEastSlot) { [System.Drawing.Color]::FromArgb(150, 176, 23, 34) } elseif ($script:Theme -eq '暖彩') { [System.Drawing.Color]::FromArgb(150, 178, 118, 192) } else { [System.Drawing.Color]::FromArgb(150, 150, 124, 255) }
        $slotEdgeOff = if ($isEastSlot) { [System.Drawing.Color]::FromArgb(54, 54, 66) } else { $C_LINE }
        $pE = if ($script:slotFocus) {
            New-Object System.Drawing.Pen ($slotEdgeOn), 1
        } else {
            New-Object System.Drawing.Pen ($slotEdgeOff), 1
        }
        $g.DrawPath($pE, $slot)
        $pE.Dispose()
        $slot.Dispose()
        # 左侧 folder 图标
        if ($null -ne $script:FamIcon) {
            $gi = Ig "folder"
            if ($gi.Length -gt 0) {
                $fi = New-Object System.Drawing.Font($script:FamIcon, (16 * $sc), [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
                $sfm = New-Object System.Drawing.StringFormat
                $sfm.Alignment = [System.Drawing.StringAlignment]::Center
                $sfm.LineAlignment = [System.Drawing.StringAlignment]::Center
                $slotIc = if ($isEastSlot) { [System.Drawing.Color]::FromArgb(200, 212, 175, 90) } elseif ($script:Theme -eq '暖彩') { [System.Drawing.Color]::FromArgb(200, 240, 196, 112) } else { [System.Drawing.Color]::FromArgb(200, 199, 178, 255) }
                $sbIc = New-Object System.Drawing.SolidBrush ($slotIc)
                $g.DrawString($gi, $fi, $sbIc, (New-Object System.Drawing.RectangleF -ArgumentList @(([single]$rx), ([single]$ry), ([single]$iw), ([single]$rh))), $sfm)
                $sbIc.Dispose(); $fi.Dispose(); $sfm.Dispose()
            }
        }
        # 图标与文字之间的竖分隔线
        $slotSep = if ($isEastSlot) { [System.Drawing.Color]::FromArgb(46, 46, 56) } elseif ($script:Theme -eq '暖彩') { [System.Drawing.Color]::FromArgb(44, 70, 52, 74) } else { [System.Drawing.Color]::FromArgb(44, 40, 66) }
        $pSep = New-Object System.Drawing.Pen ($slotSep), 1
        $g.DrawLine($pSep, [single]($rx + $iw), [single]($ry + 7 * $sc), [single]($rx + $iw), [single]($ry + $rh - 7 * $sc))
        $pSep.Dispose()
        # 底部条：焦点时压亮
        $ba = if ($script:slotFocus) { 200 } else { 92 }
        $slotBar = if ($isEastSlot) { [System.Drawing.Color]::FromArgb($ba, 212, 175, 90) } elseif ($script:Theme -eq '暖彩') { [System.Drawing.Color]::FromArgb($ba, 178, 118, 192) } else { [System.Drawing.Color]::FromArgb($ba, 150, 124, 255) }
        $pU = New-Object System.Drawing.Pen ($slotBar), (2 * $sc)
        $g.DrawLine($pU, [single]($rx + $n), [single]($ry + $rh - 1), [single]($rx + $rw), [single]($ry + $rh - 1))
        $pU.Dispose()
    }
})

$lblRoot = New-Object System.Windows.Forms.Label
$lblRoot.Text = "游戏根目录"
$lblRoot.AutoSize = $true
$lblRoot.Location = New-Object System.Drawing.Point((S 24), (S 19))
$lblRoot.ForeColor = $C_GOLD
$lblRoot.Font = New-Object System.Drawing.Font($F_MAIN, 8.5)
$top.Controls.Add($lblRoot)

$txtRoot = New-Object System.Windows.Forms.TextBox
$txtRoot.Text = $Root
$txtRoot.Location = New-Object System.Drawing.Point(((S 122) + (S 34)), (S 26))
$txtRoot.Width = 880
$txtRoot.Height = (S 24)
$txtRoot.BackColor = $C_PANEL
$txtRoot.ForeColor = $C_INK
$txtRoot.BorderStyle = "None"
$txtRoot.Font = New-Object System.Drawing.Font($F_MAIN, 9.5)
$top.Controls.Add($txtRoot)
$txtRoot.add_Enter({ $script:slotFocus = $true; $top.Invalidate() })
$txtRoot.add_Leave({ $script:slotFocus = $false; $top.Invalidate() })

$btnBrowse = New-Object Scarlet.BevelButton
$btnBrowse.TextMain = "浏览"
$btnBrowse.Icon = [Scarlet.BtnIcon]::Folder
$btnBrowse.Face = $C_DARK_BTN
$btnBrowse.Accent = [System.Drawing.Color]::FromArgb(120, 112, 160)
$btnBrowse.Ink = $C_INK
$btnBrowse.SubInk = $C_GREY
$btnBrowse.Index = ""
$btnBrowse.GemTag = "nav"
$btnBrowse.SmallNotch = $true
$btnBrowse.Size = New-Object System.Drawing.Size((S 100), (S 40))
$btnBrowse.Location = New-Object System.Drawing.Point(1002, 10)
$top.Controls.Add($btnBrowse)

$btnOpenOut = New-Object Scarlet.BevelButton
$btnOpenOut.TextMain = "打开输出"
$btnOpenOut.Icon = [Scarlet.BtnIcon]::Box
$btnOpenOut.Face = $C_DARK_BTN
$btnOpenOut.Accent = [System.Drawing.Color]::FromArgb(120, 112, 160)
$btnOpenOut.Ink = $C_INK
$btnOpenOut.Size = New-Object System.Drawing.Size((S 126), (S 40))
$btnOpenOut.GemTag = "output"
$btnOpenOut.SmallNotch = $true
$btnOpenOut.Location = New-Object System.Drawing.Point(1106, 10)
$top.Controls.Add($btnOpenOut)

# 左侧导航轴
$side = New-Object System.Windows.Forms.Panel
$side.Width = (S 344)
$side.BackColor = $C_RAIL
$form.Controls.Add($side)
$side.add_Paint({
    param($s, $e)
    $g = $e.Graphics
    $sc = $script:SC
    $w = $side.Width
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    # 漫画网点底
    $g.FillRectangle($script:DotBrush, 0, 0, $w, $side.Height)
    $pLine = New-Object System.Drawing.Pen $C_LINE, 1
    $g.DrawLine($pLine, ($w - 1), 0, ($w - 1), $side.Height)

    # 顶部品牌行：四色菱形（降饱和）+ 英文名
    if ($script:Theme -eq '东方') {
        $colors = @(
            [System.Drawing.Color]::FromArgb(84, 150, 158),
            [System.Drawing.Color]::FromArgb(168, 92, 132),
            [System.Drawing.Color]::FromArgb(186, 164, 102),
            [System.Drawing.Color]::FromArgb(112, 158, 108))
    } elseif ($script:Theme -eq '暖彩') {
        $colors = @(
            [System.Drawing.Color]::FromArgb(240, 196, 112),
            [System.Drawing.Color]::FromArgb(230, 42, 64),
            [System.Drawing.Color]::FromArgb(178, 118, 192),
            [System.Drawing.Color]::FromArgb(152, 192, 188))
    } else {
        $colors = @(
            [System.Drawing.Color]::FromArgb(96, 196, 255),
            [System.Drawing.Color]::FromArgb(150, 124, 255),
            [System.Drawing.Color]::FromArgb(216, 96, 176),
            [System.Drawing.Color]::FromArgb(120, 210, 180))
    }
    for ($k = 0; $k -lt 4; $k++) {
        $cx = (32 + $k * 14) * $sc; $cy = 33 * $sc
        $pts = @(
            (New-Object System.Drawing.Point([int]$cx, [int]($cy - 6*$sc))),
            (New-Object System.Drawing.Point([int]($cx + 4*$sc), [int]$cy)),
            (New-Object System.Drawing.Point([int]$cx, [int]($cy + 6*$sc))),
            (New-Object System.Drawing.Point([int]($cx - 4*$sc), [int]$cy)))
        $br = New-Object System.Drawing.SolidBrush $colors[$k]
        $g.FillPolygon($br, $pts)
        $br.Dispose()
    }
    $fEn = New-Object System.Drawing.Font($F_NUM, 8)
    $bEn = New-Object System.Drawing.SolidBrush ($C_GREY)
    $g.DrawString("SCARLET WEBWAY", $fEn, $bEn, (98*$sc), (26*$sc))
    $g.DrawLine($pLine, (28*$sc), (54*$sc), ($w - (28*$sc)), (54*$sc))

    # 版本/装扮下拉的小标题由 Layout 定位；只在按钮完成首次排版后绘制，避免启动瞬间画到负坐标。
    $isEast = ($script:Theme -eq '东方')
    if ($null -ne $btnVer -and $btnVer.Top -gt (50 * $sc)) {
        $sectionFont = New-Object System.Drawing.Font($F_MAIN, 8.5, [System.Drawing.FontStyle]::Bold)
        $sectionBrush = New-Object System.Drawing.SolidBrush($C_GREY)
        $labelX = [single](28 * $sc)
        $g.DrawString("人物版本", $sectionFont, $sectionBrush, $labelX, [single]($btnVer.Top - (18 * $sc)))
        if ($null -ne $btnOutfit -and $btnOutfit.Visible -and $btnOutfit.Top -gt (50 * $sc)) {
            $g.DrawString("装扮 / 发型", $sectionFont, $sectionBrush, $labelX, [single]($btnOutfit.Top - (18 * $sc)))
        } elseif ($null -ne $btnOutfit -and $btnOutfit.Top -gt (50 * $sc)) {
            # v1/v2 保留装扮槽位高度，但用一行说明替代不存在的换装入口，避免误以为素材丢失。
            $modeHint = "旧版整身素材；无换装分层"
            if ($script:ArtVer -eq 2) { $modeHint = "表情定稿线；发型服装为整身效果" }
            $hintFont = New-Object System.Drawing.Font($F_MAIN, 8)
            $g.DrawString($modeHint, $hintFont, $sectionBrush, $labelX, [single]($btnOutfit.Top - (17 * $sc)))
            $hintFont.Dispose()
        }
        $sectionBrush.Dispose()
        $sectionFont.Dispose()
    }

    # ---- 立绘框（galgame 式）：双线框 + 四角星 + 角标 ----
    if ($null -ne $script:chibiRef) {
        $cb = $script:chibiRef
        $bx = $cb.Left - 5 * $sc
        $by = $cb.Top - 6 * $sc
        $bw = $cb.Width + 10 * $sc
        $bh = $cb.Height + 12 * $sc
        # 立绘背后的放射线（漫画聚焦感）：只画在框内，立绘透明处自然透出
        $cx0 = $bx + $bw / 2
        $cy0 = $by + $bh * 0.4
        $oldClip = $g.Clip
        $g.SetClip((New-Object System.Drawing.RectangleF -ArgumentList @(([single]($bx + 3 * $sc)), ([single]($by + 3 * $sc)), ([single]($bw - 6 * $sc)), ([single]($bh - 6 * $sc)))))
        $rayCol = if ($isEast) { [System.Drawing.Color]::FromArgb(20, 214, 218, 232) } elseif ($script:Theme -eq '暖彩') { [System.Drawing.Color]::FromArgb(20, 178, 118, 192) } else { [System.Drawing.Color]::FromArgb(20, 96, 196, 255) }
        $rp = New-Object System.Drawing.Pen -ArgumentList @($rayCol, [single]1)
        for ($aDeg = 0; $aDeg -lt 360; $aDeg += 12) {
            $rad = $aDeg * [Math]::PI / 180
            $r1 = 26 * $sc
            $r2 = 420 * $sc
            $x1 = $cx0 + [Math]::Cos($rad) * $r1
            $y1 = $cy0 + [Math]::Sin($rad) * $r1
            $x2 = $cx0 + [Math]::Cos($rad) * $r2
            $y2 = $cy0 + [Math]::Sin($rad) * $r2
            $g.DrawLine($rp, [single]$x1, [single]$y1, [single]$x2, [single]$y2)
        }
        $rp.Dispose()
        $g.SetClip($oldClip, [System.Drawing.Drawing2D.CombineMode]::Replace)
        # 霓虹：立绘两侧七色晶翼呼应（东方主题不画）
        if (-not $isEast) {
            Draw-WingCrystals $g $bx $by $bw $bh $script:SC
        }
        $frameOut = if ($isEast) { [System.Drawing.Color]::FromArgb(58, 58, 70) } else { $C_LINE }
        $penOut = New-Object System.Drawing.Pen -ArgumentList @($frameOut, [single]1)
        $g.DrawRectangle($penOut, $bx, $by, $bw, $bh)
        $penOut.Dispose()
        $frameIn = if ($isEast) { [System.Drawing.Color]::FromArgb(72, 212, 175, 90) } elseif ($script:Theme -eq '暖彩') { [System.Drawing.Color]::FromArgb(72, 240, 196, 112) } else { [System.Drawing.Color]::FromArgb(72, 96, 196, 255) }
        $penIn = New-Object System.Drawing.Pen -ArgumentList @($frameIn, [single]1)
        $g.DrawRectangle($penIn, ($bx + 2 * $sc), ($by + 2 * $sc), ($bw - 4 * $sc), ($bh - 4 * $sc))
        $penIn.Dispose()
        # 四角星压在框的四角
        $cornerStar = if ($isEast) { [System.Drawing.Color]::FromArgb(200, 212, 175, 90) } elseif ($script:Theme -eq '暖彩') { [System.Drawing.Color]::FromArgb(200, 240, 196, 112) } else { [System.Drawing.Color]::FromArgb(200, 199, 178, 255) }
        foreach ($pt in @(
            @(($bx + $bw / 2), $by),
            @(($bx + $bw / 2), ($by + $bh)),
            @($bx, ($by + $bh / 2)),
            @(($bx + $bw), ($by + $bh / 2)))) {
            Draw-Star $g $pt[0] $pt[1] (4.5 * $sc) $cornerStar
        }
        # 名牌放在框内顶部并加暗影，避免 v3 多一个装扮按钮时与框外标题/按钮相撞。
        $fName = New-Object System.Drawing.Font($F_MAIN, 8.5)
        $bName = New-Object System.Drawing.SolidBrush ($C_INK)
        $bNameShadow = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(190, 0, 0, 0))
        $nameX = $bx + (10 * $sc)
        $nameY = $by + (8 * $sc)
        $g.DrawString("芙兰朵露 · FLANDRE", $fName, $bNameShadow, ($nameX + 1), ($nameY + 1))
        $g.DrawString("芙兰朵露 · FLANDRE", $fName, $bName, $nameX, $nameY)
        $fName.Dispose(); $bName.Dispose(); $bNameShadow.Dispose()
        # 顶部右侧编号
        $fNo = New-Object System.Drawing.Font($F_NUM, 8)
        $bNo = New-Object System.Drawing.SolidBrush $C_GOLD
        $bNoShadow = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(190, 0, 0, 0))
        $txtNo = "No.0$ArtVer"
        $szNo = $g.MeasureString($txtNo, $fNo)
        $noX = $bx + $bw - $szNo.Width - (10 * $sc)
        $noY = $by + (8 * $sc)
        $g.DrawString($txtNo, $fNo, $bNoShadow, ($noX + 1), ($noY + 1))
        $g.DrawString($txtNo, $fNo, $bNo, $noX, $noY)
        $fNo.Dispose(); $bNo.Dispose(); $bNoShadow.Dispose()
    }

    # ---- 立绘下方台词/操作提示卡：接住侧栏剩余纵向空间，不再把台词压在人物脚上 ----
    $dialog = $script:dialogRect
    if ($null -ne $dialog -and $dialog.Width -gt 0 -and $dialog.Height -gt 0) {
        $cardBg = if ($isEast) { [System.Drawing.Color]::FromArgb(214, 18, 16, 22) } else { [System.Drawing.Color]::FromArgb(214, 28, 18, 40) }
        $cardPenColor = if ($isEast) { [System.Drawing.Color]::FromArgb(120, 176, 132, 74) } elseif ($script:Theme -eq '暖彩') { [System.Drawing.Color]::FromArgb(120, 230, 150, 92) } else { [System.Drawing.Color]::FromArgb(110, 120, 104, 178) }
        $cardAccent = if ($isEast) { [System.Drawing.Color]::FromArgb(220, 212, 175, 90) } elseif ($script:Theme -eq '暖彩') { [System.Drawing.Color]::FromArgb(220, 230, 120, 92) } else { [System.Drawing.Color]::FromArgb(220, 216, 96, 176) }

        $cardBrush = New-Object System.Drawing.SolidBrush($cardBg)
        $cardPen = New-Object System.Drawing.Pen -ArgumentList @($cardPenColor, [single]1)
        $g.FillRectangle($cardBrush, $dialog)
        $g.DrawRectangle($cardPen, $dialog.X, $dialog.Y, $dialog.Width, $dialog.Height)
        $g.FillRectangle((New-Object System.Drawing.SolidBrush($cardAccent)), $dialog.X, $dialog.Y, [int](3 * $sc), $dialog.Height)
        $cardBrush.Dispose(); $cardPen.Dispose()

        $qtTxt = [string]$script:quoteText
        if ($qtTxt.Length -gt 0) {
            $qf = New-Object System.Drawing.Font($F_MAIN, 9)
            $qbr = New-Object System.Drawing.SolidBrush $C_INK
            $qsf = New-Object System.Drawing.StringFormat
            $qsf.Trimming = [System.Drawing.StringTrimming]::EllipsisCharacter
            $qRect = New-Object System.Drawing.RectangleF -ArgumentList @(
                [single]($dialog.X + (14 * $sc)), [single]($dialog.Y + (9 * $sc)),
                [single]($dialog.Width - (26 * $sc)), [single](22 * $sc))
            $g.DrawString($qtTxt, $qf, $qbr, $qRect, $qsf)
            $qf.Dispose(); $qbr.Dispose(); $qsf.Dispose()
        }

        $lineY = $dialog.Y + [int](34 * $sc)
        $hintPen = New-Object System.Drawing.Pen -ArgumentList @([System.Drawing.Color]::FromArgb(70, $C_LINE.R, $C_LINE.G, $C_LINE.B), [single]1)
        $g.DrawLine($hintPen, ($dialog.X + (14 * $sc)), $lineY, ($dialog.Right - (14 * $sc)), $lineY)
        $hintPen.Dispose()

        $hf = New-Object System.Drawing.Font($F_MAIN, 7.8)
        $hbr = New-Object System.Drawing.SolidBrush $C_GREY
        $hintText = "左键互动 · 右键切换表情"
        $hRect = New-Object System.Drawing.RectangleF -ArgumentList @(
            [single]($dialog.X + (14 * $sc)), [single]($dialog.Y + (42 * $sc)),
            [single]($dialog.Width - (26 * $sc)), [single](20 * $sc))
        $g.DrawString($hintText, $hf, $hbr, $hRect)
        $hf.Dispose(); $hbr.Dispose()
    }

    $pLine.Dispose(); $bEn.Dispose(); $fEn.Dispose()
})

# 立绘位（左下，独立区域，不挡按钮）
$chibi = New-Object Scarlet.ChibiPanel
$chibi.Size = New-Object System.Drawing.Size((S 316), (S 344))
$chibi.Location = New-Object System.Drawing.Point((S 14), (S 440))
$script:chibiRef = $chibi   # 供侧栏 Paint 画立绘框用（避免 Paint 时变量未定义）
# 读图不锁文件：先读进内存再解码，界面运行中也能直接换素材
function Load-ArtFile([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    $fs = $null; $msv = $null; $img = $null
    try {
        $fs = [System.IO.File]::Open($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        $msv = New-Object System.IO.MemoryStream
        $fs.CopyTo($msv)
        $msv.Position = 0
        $img = [System.Drawing.Image]::FromStream($msv)
        return (New-Object System.Drawing.Bitmap $img)
    }
    catch { return $null }
    finally {
        if ($img) { $img.Dispose() }
        if ($msv) { $msv.Dispose() }
        if ($fs) { $fs.Dispose() }
    }
}

# 只用于“这一组位图确认为当前版本/当前造型独占”的场景；共享缓存不能走这里。
function Dispose-ExclusiveArtArray($images) {
    if (-not $images) { return }
    foreach ($img in @($images)) {
        if ($null -ne $img) {
            try { $img.Dispose() } catch { }
        }
    }
}

# 身体层（已剥掉晶翼）+ 四象限晶翼层：翅膀可以单独摆，身体盖住翼根
$nwDir = Join-Path (Join-Path $ArtDir "856") "无翼"
if ($ArtVer -eq 1) { $nwDir = Join-Path $ArtDir "无翼" }
if ($ArtVer -eq 2) { $nwDir = Join-Path (Join-Path $ArtDir "856") "无翼_母版" }
$script:nwDir = $nwDir
Write-ConsoleLine ("立绘版本：v{0}  素材 {1}" -f $ArtVer, $nwDir)
# 版本2 母版：身体_立绘.png/身体_闭眼.png 是剥皮不彻底的残影版（两侧黑丝缕），统一用干净无翼版；其余版本沿用立绘/闭眼
if ($ArtVer -eq 2) {
    $artPath = Join-Path $nwDir "身体_无翼.png"
    $blinkPath = Join-Path $nwDir "身体_无翼_闭眼.png"
} else {
    $artPath = Join-Path $nwDir "身体_立绘.png"
    $blinkPath = Join-Path $nwDir "身体_闭眼.png"
}
$chibi.Art = Load-ArtFile $artPath
# 闭眼帧（与立绘同尺寸，只有眼睛不同）
$chibi.ArtBlink = Load-ArtFile $blinkPath

$wingFiles = @{ UL = '翼_UL.png'; UR = '翼_UR.png'; LL = '翼_LL.png'; LR = '翼_LR.png' }
$script:wingPath = @{}
$wingImgs = @{}
foreach ($wk in $wingFiles.Keys) {
    $wp = Join-Path $nwDir $wingFiles[$wk]
    $script:wingPath[$wk] = $wp
    $wingImgs[$wk] = Load-ArtFile $wp
}
$chibi.WingUL = $wingImgs['UL']
$chibi.WingUR = $wingImgs['UR']
$chibi.WingLL = $wingImgs['LL']
$chibi.WingLR = $wingImgs['LR']
# 侧后视版（B2）：同一批晶体压窄成薄片，扇到背后时淡入替换正面；缺了自动退回纯正面
$sideFiles = @{ UL = '翼_UL_侧.png'; UR = '翼_UR_侧.png'; LL = '翼_LL_侧.png'; LR = '翼_LR_侧.png' }
$sideImgs = @{}
foreach ($wk in $sideFiles.Keys) {
    $sp = Join-Path $nwDir $sideFiles[$wk]
    if (Test-Path -LiteralPath $sp) { $sideImgs[$wk] = Load-ArtFile $sp }
}
if ($sideImgs.Count -eq 4) {
    $chibi.WingUL_S = $sideImgs['UL']
    $chibi.WingUR_S = $sideImgs['UR']
    $chibi.WingLL_S = $sideImgs['LL']
    $chibi.WingLR_S = $sideImgs['LR']
}
# 枝条层（扇动档才甩，呼吸档不动）；缺了不影响用，只是枝条不再跟扇
$stemPath = Join-Path $nwDir "翼_枝.png"
if (Test-Path -LiteralPath $stemPath) {
    $chibi.WingStem = Load-ArtFile $stemPath
    $script:stemPath = $stemPath
}
$script:wingOk = [bool]($chibi.WingUL -and $chibi.WingUR -and $chibi.WingLL -and $chibi.WingLR)
# 分层素材缺一张就整体退回整图模式，宁可不摆翼也不要缺半边
if (-not $script:wingOk) {
    $artPath = Join-Path $ArtDir "芙兰朵露_立绘.png"
    $chibi.Art = Load-ArtFile $artPath
    $blinkPath = Join-Path $ArtDir "芙兰朵露_立绘_闭眼_本地.png"
    $chibi.ArtBlink = Load-ArtFile $blinkPath
}

# ---- 新版分层扇翼：无翼身体 + 13 档预渲染翼帧（优先启用，缺则退回四象限）----
$layBodyPath = Join-Path $nwDir "身体_无翼.png"
$layBlinkPath = Join-Path $nwDir "身体_无翼_闭眼.png"
$frameDir = Join-Path $nwDir "翼_帧"
$breathDir = Join-Path $nwDir "翼_呼吸"
# 路线 B：加载逐片晶体节点；先清空旧节点，素材/配置齐全才启用，否则回退整帧
function Load-WingNodes([string]$dir) {
    $chibi.WingNodes = $null
    $chibi.WingNodesOn = $false
    $nodeDir = Join-Path $dir "晶体"
    $nodeJson = Join-Path $nodeDir "nodes.json"
    if (-not (Test-Path -LiteralPath $nodeJson)) { return }
    try {
        $nodeCfg = Get-Content -LiteralPath $nodeJson -Raw -Encoding UTF8 | ConvertFrom-Json
        $nodeList = New-Object 'System.Collections.Generic.List[Scarlet.WingNode]'
        $nodeOk = $true
        foreach ($n in $nodeCfg.nodes) {
            $nimg = Load-ArtFile (Join-Path $nodeDir $n.file)
            if (-not $nimg) { $nodeOk = $false; break }
            $node = New-Object Scarlet.WingNode
            $node.Img = $nimg
            $node.Cx = [single]$n.center_rel[0]
            $node.Cy = [single]$n.center_rel[1]
            $node.Lag = [single]$n.lag
            $node.AmpDeg = [single]$n.amp_deg
            $node.FloatPx = [single]$n.float_px
            $node.Dir = [single]$n.dir
            $node.BoxH = [single]($n.box_px[3] - $n.box_px[1])
            $nodeList.Add($node)
        }
        if ($nodeOk -and $nodeList.Count -gt 0) {
            $chibi.WingNodes = $nodeList.ToArray()
            $chibi.WingNodesOn = $true
            Write-DiagFile ("晶体节点：{0} 颗已加载（路线 B 逐片摆动）" -f $nodeList.Count)
        }
    } catch {
        Write-Warning ("晶体节点加载失败，回退整帧：" + $_.Exception.Message)
        Write-DiagFile ("晶体节点加载失败，回退整帧：" + $_.Exception.Message)
    }
}
function Load-FrameSet([string]$dir, [int]$n) {
    $list = New-Object System.Collections.Generic.List[System.Drawing.Image]
    for ($i = 0; $i -lt $n; $i++) {
        $fi = Load-ArtFile (Join-Path $dir ('翼_{0:D2}.png' -f $i))
        if ($fi) { [void]$list.Add($fi) }
    }
    if ($list.Count -eq $n) { return $list.ToArray() }
    foreach ($x in $list) { $x.Dispose() }
    return $null
}

function Ensure-SweepFrames([bool]$big) {
    if ($big) {
        if ($script:sweepBigFrames) { return $true }
        if ($script:sweepBigTried) { return $false }
        $script:sweepBigTried = $true
        if ($script:sweepBigFrameDir -and (Test-Path -LiteralPath $script:sweepBigFrameDir)) {
            $frames = Load-FrameSet $script:sweepBigFrameDir 13
            if ($frames) {
                $script:sweepBigFrames = $frames
                $chibi.WingSweepBigFrames = $frames
                return $true
            }
        }
        return $false
    }

    if ($script:sweepFrames) { return $true }
    if ($script:sweepTried) { return $false }
    $script:sweepTried = $true
    if ($script:sweepFrameDir -and (Test-Path -LiteralPath $script:sweepFrameDir)) {
        $frames = Load-FrameSet $script:sweepFrameDir 13
        if ($frames) {
            $script:sweepFrames = $frames
            $chibi.WingSweepFrames = $frames
            return $true
        }
    }
    return $false
}

# 节点模式的后收由 C# 直接变换晶体，不依赖整帧；普通帧模式才懒加载对应 PNG 组。
function Set-WingSweepState([bool]$active, [bool]$big) {
    if (-not $active) {
        $chibi.WingUseSweep = $false
        $chibi.WingUseSweepBig = $false
        return
    }

    $nodesOn = ($chibi.WingNodesOn -and $null -ne $chibi.WingNodes -and $chibi.WingNodes.Length -gt 0)
    if ($nodesOn) {
        $chibi.WingUseSweep = $true
        $chibi.WingUseSweepBig = $big
        return
    }

    $smallOk = Ensure-SweepFrames $false
    $bigOk = $false
    if ($big) { $bigOk = Ensure-SweepFrames $true }
    $chibi.WingUseSweep = ($smallOk -or $bigOk)
    $chibi.WingUseSweepBig = $bigOk
}
$layBody = Load-ArtFile $layBodyPath
$layBlink = Load-ArtFile $layBlinkPath
# 固定组件底座：v4 光头底（发型件叠在此之上，Body 不随发型档切换）
$baseBodyPath = Join-Path $nwDir 'v4\身体_光头.png'
$script:baseBody = Load-ArtFile $baseBodyPath
$layFrames = Load-FrameSet $frameDir 13
$layBreath = Load-FrameSet $breathDir 17
# 扇背帧只在跳跃/定时后收时才用；节点模式由 C# 直接摆晶体，不需要这两套整帧。
$script:sweepFrameDir = Join-Path $nwDir "翼_扇背"
$script:sweepBigFrameDir = Join-Path $nwDir "翼_扇背_大"
$script:sweepFrames = $null
$script:sweepBigFrames = $null
$script:sweepTried = $false
$script:sweepBigTried = $false
Write-DiagFile ("[调试] 启动加载 layBody={0} layBlink={1} baseBody={2} layFrames={3} breath={4} sweep=lazy sweepBig=lazy" -f `
    [bool]$layBody, [bool]$layBlink, [bool]$script:baseBody, `
    $(if($layFrames){$layFrames.Length}else{0}), [bool]$layBreath)
if ($layBody -and $layFrames) {
    if ($ArtVer -eq 2) {
        # 母版整身档：Body/Art 直接挂母版整身 + 母版闭眼帧（不套光头底座）
        $chibi.Body = $layBody
        $chibi.BodyBlink = $layBlink
        $chibi.Art = $layBody
        $chibi.ArtBlink = $layBlink
    } else {
        # 组件底座档：恒定 v4 光头底；底座为空（版本1 原画无光头件）时回退母版整身，避免 Art/Body 置空导致空白
        if ($script:baseBody) {
            $chibi.Body = $script:baseBody
            $chibi.Art = $script:baseBody
        } else {
            $chibi.Body = $layBody
            $chibi.Art = $layBody
        }
        $chibi.BodyBlink = $null
        $chibi.ArtBlink = $null
    }
    $chibi.WingFrames = $layFrames
    if ($layBreath) { $chibi.WingBreathFrames = $layBreath }
    # 扇背帧保持 null，首次跳跃/定时后收时由 Set-WingSweepState 按需加载。
    # 兜底：任一主体层被置空时回退无翼整身，避免实机空白（根因以 输出\诊断日志.txt 为准）
    if ($null -eq $chibi.Body) { $chibi.Body = $layBody }
    if ($null -eq $chibi.Art)  { $chibi.Art = $layBody }
    $chibi.EyeFollow = Load-ArtFile (Join-Path $nwDir "虹膜_跟随.png")
    $chibi.LegacyCoords = ($ArtVer -eq 1)
    $artPath = $layBodyPath
    $blinkPath = $layBlinkPath
    $script:wingOk = $true
    Write-DiagFile ("[调试] 分层挂载完成 Body={0} Art={1} BodyBlink={2} WingFrames={3}" -f `
        [bool]$chibi.Body, [bool]$chibi.Art, [bool]$chibi.BodyBlink, $(if($chibi.WingFrames){$chibi.WingFrames.Length}else{0}))
}
else {
    Write-Warning "翼帧/无翼身体缺失（$frameDir），回退四象限翼"
    Write-DiagFile "[调试] 未进分层分支：layBody 或 layFrames 为空，走四象限翼回退"
}

# ---- 路线 B：逐片晶体节点（各片独立错相摆动）；素材/配置齐全才启用，否则回退整帧 ----
if ($layBody) { Load-WingNodes $nwDir }

# 分层翼帧/晶体节点启用后，旧四象限与侧视翼片不会再被绘制；枝条仅节点模式使用。
if ($layBody -and $layFrames) {
    foreach ($wk in @('UL', 'UR', 'LL', 'LR')) {
        if ($wingImgs.ContainsKey($wk)) { Dispose-ExclusiveArtArray $wingImgs[$wk] }
        if ($sideImgs.ContainsKey($wk)) { Dispose-ExclusiveArtArray $sideImgs[$wk] }
        $chibi."Wing$wk" = $null
        $chibi."Wing${wk}_S" = $null
    }
    $wingImgs.Clear()
    $sideImgs.Clear()
    if (-not $chibi.WingNodesOn -and $null -ne $chibi.WingStem) {
        Dispose-ExclusiveArtArray $chibi.WingStem
        $chibi.WingStem = $null
    }
}

# 表情帧（同一画布尺寸的整图，只多了脸红/汗滴/音符这些叠加层）
$script:exp = @{}
$script:expPath = @{}
$script:expBody = @{}
$script:expBodyPath = @{}
foreach ($en in @('脸红', '汗滴', '音符', '惊讶')) {
    $ep = Join-Path $nwDir "身体_$en.png"
    if ($ArtVer -ne 1 -and -not (Test-Path -LiteralPath $ep)) { $ep = Join-Path (Join-Path $ArtDir "856\表情") "$en.png" }
    if (-not (Test-Path -LiteralPath $ep)) { $ep = Join-Path (Join-Path $ArtDir "表情") "$en.png" }
    $script:expPath[$en] = $ep
    $img = Load-ArtFile $ep
    if ($img) { $script:exp[$en] = $img }
    $bp = Join-Path $nwDir "身体_无翼_$en.png"
    $script:expBodyPath[$en] = $bp
    $bimg = Load-ArtFile $bp
    if ($bimg) { $script:expBody[$en] = $bimg }
}
function Set-Expression([string]$name, [double]$sec) {
    if ($null -eq $script:exp) { Write-Warning "临时表情未触发：exp 未加载"; return }
    $img = $script:exp[$name]
    if ($null -eq $img) { Write-Warning ("临时表情未触发：{0} 整帧缺失" -f $name); return }
    $script:curExpr = $name
    # 临时帧优先用无翼干净帧（母版/底座同源）；ArtAlt/BodyAlt 都挂干净帧，避免顶层带枝带翼整帧的枝条压到身体正中
    $bodyAltImg = if ($script:expBody.ContainsKey($name)) { $script:expBody[$name] } else { $img }
    $chibi.ArtAlt = $bodyAltImg
    $chibi.BodyAlt = $bodyAltImg
    # 真分层：优先贴片（缺则 $null，控件自动回退 BodyAlt 整帧）
    if ($script:expChip -and $script:expChip.ContainsKey($name)) { $chibi.AltChip = $script:expChip[$name] } else { $chibi.AltChip = $null }
    Write-ConsoleLine ("临时表情：{0}（{1} 秒，贴片={2}）" -f $name, $sec, [bool]$chibi.AltChip)
    $chibi.AltUntil = [DateTime]::Now.AddSeconds($sec)
    $chibi.Invalidate()
}

# ---- 表情层：整身帧（normal/smile/angry/shy/sleepy/surprise），交叉淡化 0.12 秒 ----
$faceDir = Join-Path $nwDir "表情_层"
$script:faceFileNames = @('00_normal', '01_smile', '02_angry', '03_shy', '04_sleepy', '05_surprise')
# 版本2 母版：01_smile 退出轮切（本体图保留不动），只挂其余 5 帧
if ($ArtVer -eq 2) { $script:faceFileNames = @('00_normal', '02_angry', '03_shy', '04_sleepy', '05_surprise') }
$script:facePaths = @()
foreach ($fn in $script:faceFileNames) { $script:facePaths += (Join-Path $faceDir "$fn.png") }

function Load-FaceSet {
    $list = New-Object System.Collections.Generic.List[System.Drawing.Image]
    foreach ($p in $script:facePaths) {
        if (Test-Path -LiteralPath $p) {
            $im = Load-ArtFile $p
            if ($im) { [void]$list.Add($im) }
        }
    }
    return ,$list.ToArray()
}

$faces = Load-FaceSet
if ($faces.Length -ge 2) {
    $chibi.BodyFaces = $faces
    $chibi.FaceIdx = 0
    $chibi.FaceFrom = 0
    $chibi.FaceMix = 1.0
    Write-ConsoleLine ("表情层已加载：{0} 张（{1}）" -f $faces.Length, $faceDir)
}
else {
    Write-Warning "表情层素材缺失（$faceDir），只用原图"
}

# ---- 固定底座配套表情整帧（表情_底座\）：与 v4 光头底同源，固定底座档挂这组 ----
$script:baseFaceDir = Join-Path $nwDir '表情_底座'
$script:baseFaceFiles = @('00_normal', '01_smile', '02_angry', '03_shy', '04_sleepy', '05_surprise')
$script:baseFacePaths = @()
foreach ($fn in $script:baseFaceFiles) { $script:baseFacePaths += (Join-Path $script:baseFaceDir "$fn.png") }
$script:baseBlinkPath = Join-Path $script:baseFaceDir '闭眼.png'
function Load-BaseFaces {
    $list = New-Object System.Collections.Generic.List[System.Drawing.Image]
    foreach ($p in $script:baseFacePaths) {
        if (Test-Path -LiteralPath $p) {
            $im = Load-ArtFile $p
            if ($im) { [void]$list.Add($im) }
        }
    }
    return ,$list.ToArray()
}
$script:baseFaces = Load-BaseFaces
$script:baseBlink = Load-ArtFile $script:baseBlinkPath

# ---- 真分层：透明表情贴片（表情_贴片\）。脸贴片 6 张全在才启用「底图+贴片」，
# 否则整组降级回上面的整身帧路径；闭眼/临时叠层贴片按张独立降级。----
function Set-ChipPaths([string]$dir) {
    $script:chipDir = Join-Path $dir "表情_贴片"
    $script:chipPaths = @()
    foreach ($fn in @('00_normal', '01_smile', '02_angry', '03_shy', '04_sleepy', '05_surprise')) {
        $script:chipPaths += (Join-Path $script:chipDir "$fn.png")
    }
    $script:blinkChipPath = Join-Path $script:chipDir "闭眼.png"
    $script:expChipPath = @{}
    foreach ($en in @('脸红', '汗滴', '音符', '惊讶')) { $script:expChipPath[$en] = Join-Path $script:chipDir "$en.png" }
}
function Reload-Chips {
    $list = New-Object System.Collections.Generic.List[System.Drawing.Image]
    $ok = $true
    foreach ($p in $script:chipPaths) {
        $im = $null
        if (Test-Path -LiteralPath $p) { $im = Load-ArtFile $p }
        if (-not $im) { $ok = $false; break }
        [void]$list.Add($im)
    }
    if ($ok -and $list.Count -eq $script:chipPaths.Count) { $chibi.FaceChips = $list.ToArray() }
    else { $chibi.FaceChips = $null }
    $chibi.BlinkChip = Load-ArtFile $script:blinkChipPath
    $script:expChip = @{}
    foreach ($en in @($script:expChipPath.Keys)) {
        $c = Load-ArtFile $script:expChipPath[$en]
        if ($c) { $script:expChip[$en] = $c }
    }
    # 当前正挂着临时表情时同步换贴片
    if ($script:curExpr -and $script:expChip.ContainsKey($script:curExpr)) {
        $chibi.AltChip = $script:expChip[$script:curExpr]
    }
}
function Get-ChipStamp {
    $s = @()
    foreach ($p in $script:chipPaths) { $s += (Get-ArtStamp $p) }
    $s += (Get-ArtStamp $script:blinkChipPath)
    foreach ($en in @($script:expChipPath.Keys)) { $s += (Get-ArtStamp $script:expChipPath[$en]) }
    return ,$s
}
Set-ChipPaths $nwDir
Reload-Chips
if ($chibi.FaceChips) {
    Write-ConsoleLine ("真分层已启用：底图 + {0} 张透明表情贴片（{1}）" -f $chibi.FaceChips.Length, $script:chipDir)
}
elseif (Test-Path -LiteralPath $script:chipDir) {
    Write-Warning "表情贴片不全（$($script:chipDir)），回退整身帧"
}

# ---- 换装（整身造型切换）：原版母版 + 两张无辫鲍勃（纯鲍勃 / 带结鲍勃）----
# AI 整身帧没有配套闭眼帧与母版贴片，切到它们时隐藏母版脸贴片，避免错位叠加；切回原版恢复。
$script:outfitIdx = 0
# ---- 发型组件层：透明头发/头饰件分组（后发先画，刘海/饰件后画）----
$script:hairDir = Join-Path $nwDir '发件'
$script:hairGroups = @{
    Back  = @('发件_后发顶.png', '发件_左后发.png', '发件_右后发.png', '发件_左侧发.png', '发件_右侧发.png')
    Front = @('发件_刘海左.png', '发件_刘海中.png', '发件_刘海右.png', '发件_蝴蝶结.png', '发件_小辫.png')
}
# v4 后梳造型发件：光头底 + 后发圈 + 帽结（独立目录，组件级叠加）
$script:v4HairDir = Join-Path $nwDir 'v4'
$script:v4HairGroups = @{
    Back  = @('发件_后发.png')
    Front = @('发件_帽结.png')
}
# v5 蓬松鲍勃发件：鲍勃主体 + 帽结（共用 v4 光头底，独立目录）
$script:v5HairDir = Join-Path $nwDir 'v5'
$script:v5HairGroups = @{
    Back  = @('发件_鲍勃.png')
    Front = @('发件_帽结.png')
}
# v6 带辫鲍勃发件：鲍勃辫主体 + 帽辫结（共用 v4 光头底，独立目录）
$script:v6HairDir = Join-Path $nwDir 'v6'
$script:v6HairGroups = @{
    Back  = @('发件_鲍勃辫.png')
    Front = @('发件_帽辫结.png')
}
function Load-HairSet([string]$dir, [string[]]$names) {
    $list = New-Object System.Collections.Generic.List[System.Drawing.Image]
    foreach ($n in $names) {
        $hp = Join-Path $dir $n
        if (Test-Path -LiteralPath $hp) { $hi = Load-ArtFile $hp; if ($hi) { [void]$list.Add($hi) } }
    }
    return ,$list.ToArray()
}
$script:masterBody = $chibi.Body
$script:masterBlink = $chibi.BodyBlink
$script:masterFaceChips = $chibi.FaceChips
$script:masterBodyFaces = $chibi.BodyFaces
$script:masterBlinkChip = $chibi.BlinkChip
$script:outfitDefs = @(
    @{ Name = 'A 鲍勃';   HairSubDir = 'v5'; HairBack = $script:v5HairGroups.Back; HairFront = $script:v5HairGroups.Front },
    @{ Name = '带辫鲍勃'; HairSubDir = 'v6'; HairBack = $script:v6HairGroups.Back; HairFront = $script:v6HairGroups.Front },
    @{ Name = '后梳v4';   HairSubDir = 'v4'; HairBack = $script:v4HairGroups.Back; HairFront = $script:v4HairGroups.Front },
    @{ Name = '原版母版'; Body = $layBodyPath; Blink = $layBlinkPath; HairSubDir = '发件'; HairBack = $script:hairGroups.Back; HairFront = $script:hairGroups.Front }
)
function Resolve-HairDir($def) {
    if ($def.HairSubDir) { return (Join-Path $script:nwDir $def.HairSubDir) }
    if ($def.HairDir) { return [string]$def.HairDir }
    return $null
}
function Test-SharedOutfitImage($img, [object[]]$sharedImages) {
    if ($null -eq $img) { return $true }
    foreach ($shared in $sharedImages) {
        if ($null -ne $shared -and [object]::ReferenceEquals($img, $shared)) { return $true }
    }
    return $false
}
function Release-HairLayers {
    foreach ($prop in @('HairBack', 'HairFront')) {
        $old = $chibi.$prop
        if ($old) { Dispose-ExclusiveArtArray $old }
        $chibi.$prop = $null
    }
}
function Set-Outfit([int]$i) {
    if ($i -lt 0 -or $i -ge $script:outfitDefs.Count) { $i = 0 }
    $def = $script:outfitDefs[$i]

    # 发型件是每次切换按目录独占加载的数组；先释放上一档，避免反复换装累积 GDI 位图。
    Release-HairLayers

    $sharedBodies = @($script:baseBody, $script:masterBody)
    $sharedBlinks = @($script:baseBlink, $script:masterBlink)
    if ($def.Body) {
        # 整身兜底档：始终用当前版本身体/闭眼帧（outfitDefs 路径是启动时锁定的旧字符串，跨版本切换会残留旧版图导致尺寸错配）
        $oldBody = $chibi.Body
        $oldBlink = $chibi.BodyBlink
        $bp = $script:artPath
        if (-not (Test-Path -LiteralPath $bp)) { $bp = $def.Body }
        $newBody = Load-ArtFile $bp
        if ($newBody) {
            $chibi.Body = $newBody
            $chibi.Art = $newBody
            if (-not (Test-SharedOutfitImage $oldBody $sharedBodies) -and
                -not [object]::ReferenceEquals($oldBody, $newBody)) {
                Dispose-ExclusiveArtArray $oldBody
            }
        }

        $bpath = $script:blinkPath
        if (-not (Test-Path -LiteralPath $bpath)) { $bpath = $def.Blink }
        $newBlink = $null
        if ($bpath) { $newBlink = Load-ArtFile $bpath }
        if ($newBlink) {
            $chibi.BodyBlink = $newBlink
            $chibi.ArtBlink = $newBlink
            if (-not (Test-SharedOutfitImage $oldBlink $sharedBlinks) -and
                -not [object]::ReferenceEquals($oldBlink, $newBlink)) {
                Dispose-ExclusiveArtArray $oldBlink
            }
        }
    }
    else {
        # 固定底座：Body/Art 恒定 v4 光头底，挂底座配套表情整帧与闭眼帧；底座为空（版本1 原画）保留当前身体，不清空
        if ($script:baseBody) {
            $oldBody = $chibi.Body
            $oldBlink = $chibi.BodyBlink
            $chibi.Body = $script:baseBody
            $chibi.Art = $script:baseBody
            $chibi.BodyFaces = $script:baseFaces
            $chibi.BodyBlink = $script:baseBlink
            $chibi.ArtBlink = $script:baseBlink
            $chibi.FaceChips = $null
            $chibi.BlinkChip = $null

            # 共享底座/闭眼由脚本缓存复用，不能在这里释放；只释放上一档动态整身图。
            if (-not (Test-SharedOutfitImage $oldBody $sharedBodies)) {
                Dispose-ExclusiveArtArray $oldBody
            }
            if (-not (Test-SharedOutfitImage $oldBlink $sharedBlinks)) {
                Dispose-ExclusiveArtArray $oldBlink
            }
        }
    }
    # 发型件按档加载（后发层 + 前饰层）；母版整身自带头发，兜底档不叠组件发件，避免双影
    if (-not $def.Body) {
        $hairDirNow = Resolve-HairDir $def
        if ($def.HairBack)  { $chibi.HairBack  = Load-HairSet $hairDirNow $def.HairBack }
        if ($def.HairFront) { $chibi.HairFront = Load-HairSet $hairDirNow $def.HairFront }
    }
    # 备用层清空；母版兜底档保留 BodyFaces/FaceChips 表情链路，组件底座档已在上方清空贴片
    $chibi.ArtAlt = $null
    $chibi.BodyAlt = $null
    $chibi.AltChip = $null
    $script:curExpr = ''
    $chibi.FaceIdx = 0
    $chibi.FaceFrom = 0
    $chibi.FaceMix = 1.0
    $script:faceSlot = 0
    $script:outfitIdx = $i
    if (Get-Command Update-OutfitLabel -ErrorAction SilentlyContinue) { Update-OutfitLabel }
    $chibi.Invalidate()
}

$script:faceSlot = 0
$script:tempFaceActive = $false
$script:tempFaceUntil = [DateTime]::MinValue
$script:tempFaceReturnIdx = 0
$script:lastBtn = [System.Windows.Forms.MouseButtons]::Left
function Set-Face([int]$idx) {
    # 真分层贴片或整身帧任一可用即可切表情
    $nFace = 0
    if ($null -ne $chibi.BodyFaces) { $nFace = $chibi.BodyFaces.Length }
    if ($null -ne $chibi.FaceChips -and $chibi.FaceChips.Length -gt $nFace) { $nFace = $chibi.FaceChips.Length }
    if ($nFace -lt 2) { return }
    if ($idx -ge $nFace) { $idx = 0 }
    if ($idx -lt 0) { $idx = 0 }
    # 右键手动选脸时，即使目标和当前临时帧相同，也要取消到期自动回退。
    $script:tempFaceActive = $false
    $script:tempFaceUntil = [DateTime]::MinValue
    if ($idx -eq $chibi.FaceIdx -and $chibi.FaceMix -ge 1.0) { return }
    # 主动切表情时先清掉上一个临时表情（惊讶/脸红/汗滴等），避免它在保留期内挡住新表情切换
    $chibi.ArtAlt = $null
    $chibi.BodyAlt = $null
    $chibi.AltChip = $null
    $chibi.AltUntil = [DateTime]::MinValue
    $chibi.FaceFrom = $chibi.FaceIdx
    $chibi.FaceIdx = $idx
    $chibi.FaceMix = 0.0
    # 切到惊讶帧（按路径名识别，不写死索引：版本2 排除 01_smile 后索引会前移）时，先闪 2.5 秒"惊讶+感叹号"，再落回表情层
    $curFacePath = $script:facePaths[$idx]
    if ($curFacePath -and ($curFacePath -match '05_surprise')) { Set-Expression '惊讶' 2.5 }
    $chibi.Invalidate()
}

function Find-FaceIndex([string]$fileNamePattern) {
    for ($i = 0; $i -lt $script:facePaths.Count; $i++) {
        $leaf = Split-Path $script:facePaths[$i] -Leaf
        if ($leaf -match $fileNamePattern) { return $i }
    }
    return -1
}

# 左键连击的短时表情反应：复用表情层整身帧，到时回到右键选定的表情。
function Set-ClickFace([string]$fileNamePattern, [double]$seconds) {
    if ($null -eq $chibi.BodyFaces -or $chibi.BodyFaces.Length -lt 2) { return }
    $idx = Find-FaceIndex $fileNamePattern
    if ($idx -lt 0 -or $idx -ge $chibi.BodyFaces.Length) { return }

    if (-not $script:tempFaceActive) { $script:tempFaceReturnIdx = [int]$chibi.FaceIdx }
    $script:tempFaceActive = $true
    $script:tempFaceUntil = [DateTime]::Now.AddSeconds($seconds)

    # 连击表情不走旧的 ArtAlt 临时整身帧，避免回退到未统一的脸红/惊讶素材。
    $chibi.ArtAlt = $null
    $chibi.BodyAlt = $null
    $chibi.AltChip = $null
    $chibi.AltUntil = [DateTime]::MinValue

    if ([int]$chibi.FaceIdx -ne $idx) {
        $chibi.FaceFrom = [int]$chibi.FaceIdx
        $chibi.FaceIdx = $idx
        $chibi.FaceMix = 0.0
    }
    else {
        $chibi.FaceMix = 1.0
    }
    $chibi.Invalidate()
}

# 素材热重载：每秒比对"大小+修改时间"，变了就重读，不用重启界面
function Get-ArtStamp([string]$p) {
    if (-not (Test-Path -LiteralPath $p)) { return '0' }
    try {
        $i = Get-Item -LiteralPath $p
        return ('{0}|{1}' -f $i.Length, $i.LastWriteTimeUtc.Ticks)
    }
    catch { return '0' }
}

$script:artStamp = @{}
$script:artStamp['art'] = Get-ArtStamp $artPath
$script:artStamp['blink'] = Get-ArtStamp $blinkPath
foreach ($en in @($script:expPath.Keys)) {
    $script:artStamp["exp_$en"] = Get-ArtStamp $script:expPath[$en]
}
foreach ($en in @($script:expBodyPath.Keys)) {
    $script:artStamp["expb_$en"] = Get-ArtStamp $script:expBodyPath[$en]
}
$script:faceStamp = @()
foreach ($p in $script:facePaths) { $script:faceStamp += (Get-ArtStamp $p) }
# 真分层贴片热重载基线（Get-ArtStamp 在此之后才定义，基线只能放这里建）
$script:chipStamp = Get-ChipStamp

$script:artWatch = New-Object System.Windows.Forms.Timer
$script:artWatch.Interval = 1000
$script:artWatch.add_Tick({
    $s1 = Get-ArtStamp $artPath
    if ($s1 -ne $script:artStamp['art']) {
        $b = Load-ArtFile $artPath
        if ($b) {
            # 注意：当前 $chibi.Art 与 $chibi.Body 是同一个 Image 实例（见上面的 $chibi.Art = $layBody）。
            # 这里一旦 Dispose 旧图，Body 就指向已释放对象，OnPaint 会抛 ObjectDisposedException，
            # 整个控件画成红叉 / 进程弹 .NET 异常框。旧图交给 GC 回收即可。
            $chibi.Art = $b
            $script:artStamp['art'] = $s1
            $chibi.Invalidate()
        }
    }
    $s2 = Get-ArtStamp $blinkPath
    if ($s2 -ne $script:artStamp['blink']) {
        $b2 = Load-ArtFile $blinkPath
        if ($b2) {
            $chibi.ArtBlink = $b2
            $script:artStamp['blink'] = $s2
            $chibi.Invalidate()
        }
    }
    # 表情帧同样跟着改图走
    foreach ($en in @($script:expPath.Keys)) {
        $k3 = "exp_$en"
        $s3 = Get-ArtStamp $script:expPath[$en]
        if ($s3 -ne $script:artStamp[$k3]) {
            $b3 = Load-ArtFile $script:expPath[$en]
            if ($b3) {
                $script:exp[$en] = $b3
                $script:artStamp[$k3] = $s3
                if ($script:curExpr -eq $en) {
                    $chibi.ArtAlt = $b3
                    $chibi.Invalidate()
                }
            }
        }
        # 身体层（身体_无翼_<表情>.png）也要跟着改图走：这一层此前没人监视，
        # 结果改了文件界面照样用启动时那份旧图，且它会盖在表情层上面。
        $k4 = "expb_$en"
        $s4 = Get-ArtStamp $script:expBodyPath[$en]
        if ($s4 -ne $script:artStamp[$k4]) {
            $b4 = Load-ArtFile $script:expBodyPath[$en]
            if ($b4) {
                $script:expBody[$en] = $b4
                if ($script:curExpr -eq $en) {
                    $chibi.BodyAlt = $b4
                    $chibi.Invalidate()
                }
            }
            $script:artStamp[$k4] = $s4
        }
    }
    # 表情层（BodyFaces）热重载：任一帧变了就整组重建，当前表情索引保持不变
    # 旧数组不 Dispose：可能还有一帧正在被绘制，交给 GC 回收
    $faceChanged = $false
    for ($j = 0; $j -lt $script:facePaths.Count; $j++) {
        $sk = Get-ArtStamp $script:facePaths[$j]
        if ($sk -ne $script:faceStamp[$j]) { $faceChanged = $true; $script:faceStamp[$j] = $sk }
    }
    if ($faceChanged) {
        $nf = Load-FaceSet
        if ($nf.Length -ge 2) {
            $chibi.BodyFaces = $nf
            if ($chibi.FaceIdx -ge $nf.Length) { $chibi.FaceIdx = 0 }
            $chibi.FaceFrom = $chibi.FaceIdx
            $chibi.FaceMix = 1.0
            $chibi.Invalidate()
        }
    }
    # 真分层贴片热重载：任一贴片变了就整组重建（旧图交 GC，不 Dispose——可能正在绘制）
    $csNow = Get-ChipStamp
    $chipChanged = $false
    for ($j = 0; $j -lt $csNow.Count; $j++) {
        if ($csNow[$j] -ne $script:chipStamp[$j]) { $chipChanged = $true; break }
    }
    if ($chipChanged) {
        $script:chipStamp = $csNow
        Reload-Chips
        $chibi.Invalidate()
    }
})
$script:artWatch.Start()
$side.Controls.Add($chibi)

# ---- 运行时整套换人物（不重启）：按版本号重载身体/闭眼/四象限翼/翼帧/表情层/叠层，再重置表情与坐标算法 ----
function Set-ArtVer([int]$new) {
    if ($new -eq $script:ArtVer) { return }
    try {
        [IO.File]::WriteAllText((Join-Path $PSScriptRoot '立绘版本.txt'), [string]$new, (New-Object System.Text.UTF8Encoding($false)))
        Set-Character $new
        $script:ArtVer = $new
        Update-VerLabel
        Update-OutfitVisibility
        try { Layout-All } catch { }
        Append-Log "人物造型已切换。"
    }
    catch {
        Append-Log ("人物切换出错：" + $_.Exception.Message)
    }
}

function Set-Character([int]$ver) {
    $dir = Join-Path $ArtDir '856\无翼'
    if ($ver -eq 1) { $dir = Join-Path $ArtDir '无翼' }
    if ($ver -eq 2) { $dir = Join-Path $ArtDir '856\无翼_母版' }

    $script:nwDir = $dir
    $script:artPath = Join-Path $dir '身体_无翼.png'
    $script:blinkPath = Join-Path $dir '身体_无翼_闭眼.png'
    $script:layBodyPath = $script:artPath
    $script:layBlinkPath = $script:blinkPath

    # 四象限翼（分层缺失时的回退路径）
    $wfiles = @{ UL = '翼_UL.png'; UR = '翼_UR.png'; LL = '翼_LL.png'; LR = '翼_LR.png' }
    foreach ($wk in $wfiles.Keys) {
        $wp = Join-Path $dir $wfiles[$wk]
        $script:wingPath[$wk] = $wp
        $img = Load-ArtFile $wp
        if ($img) { $chibi.$("Wing$wk") = $img }
    }
    $stem = Join-Path $dir '翼_枝.png'
    $script:stemPath = $stem
    if (Test-Path -LiteralPath $stem) { $chibi.WingStem = Load-ArtFile $stem } else { $chibi.WingStem = $null }

    # 主体 + 分层翼帧
    $body = Load-ArtFile $script:artPath
    $blink = Load-ArtFile $script:blinkPath
    $frames = Load-FrameSet (Join-Path $dir '翼_帧') 13
    $breath = Load-FrameSet (Join-Path $dir '翼_呼吸') 17
    if (-not $body) { throw ("身体图缺失：" + $script:artPath) }
    if (-not $frames) { throw ("翼帧缺失：" + $dir + '\翼_帧') }

    # 切版本前释放上一版懒加载扇背帧；路径和“已尝试”标记随新版本重置。
    foreach ($oldSweep in @($chibi.WingSweepFrames, $chibi.WingSweepBigFrames)) {
        if ($oldSweep) { Dispose-ExclusiveArtArray $oldSweep }
    }
    $script:sweepFrames = $null
    $script:sweepBigFrames = $null
    $script:sweepTried = $false
    $script:sweepBigTried = $false
    $script:sweepFrameDir = Join-Path $dir '翼_扇背'
    $script:sweepBigFrameDir = Join-Path $dir '翼_扇背_大'

    $chibi.Body = $body
    $chibi.BodyBlink = $blink
    $chibi.Art = $body
    $chibi.ArtBlink = $blink
    $chibi.WingFrames = $frames
    $chibi.WingBreathFrames = $breath
    $chibi.WingSweepFrames = $null
    $chibi.WingSweepBigFrames = $null
    $chibi.LegacyCoords = ($ver -eq 1)
    Load-WingNodes $dir

    # 与启动路径一致：分层帧/节点启用后释放四象限回退图；枝条仅节点模式继续使用。
    foreach ($wk in @('UL', 'UR', 'LL', 'LR')) {
        $q = $chibi."Wing$wk"
        if ($q) { Dispose-ExclusiveArtArray $q }
        $s = $chibi."Wing${wk}_S"
        if ($s) { Dispose-ExclusiveArtArray $s }
        $chibi."Wing$wk" = $null
        $chibi."Wing${wk}_S" = $null
    }
    if (-not $chibi.WingNodesOn -and $null -ne $chibi.WingStem) {
        Dispose-ExclusiveArtArray $chibi.WingStem
        $chibi.WingStem = $null
    }

    # 叠层（脸红/汗滴/音符/惊讶）
    $script:exp = @{}
    $script:expPath = @{}
    $script:expBody = @{}
    $script:expBodyPath = @{}
    foreach ($en in @('脸红', '汗滴', '音符', '惊讶')) {
        $ep = Join-Path $dir "身体_$en.png"
        if (-not (Test-Path -LiteralPath $ep)) { $ep = Join-Path (Join-Path $ArtDir '表情') "$en.png" }
        $script:expPath[$en] = $ep
        $img = Load-ArtFile $ep
        if ($img) { $script:exp[$en] = $img }
        $bp = Join-Path $dir "身体_无翼_$en.png"
        $script:expBodyPath[$en] = $bp
        $bimg = Load-ArtFile $bp
        if ($bimg) { $script:expBody[$en] = $bimg }
    }

    # 表情层整身帧；版本2 母版排除 01_smile（本体保留），只挂其余 5 帧
    $script:faceFileNames = @('00_normal', '01_smile', '02_angry', '03_shy', '04_sleepy', '05_surprise')
    if ($ver -eq 2) { $script:faceFileNames = @('00_normal', '02_angry', '03_shy', '04_sleepy', '05_surprise') }
    $script:facePaths = @()
    foreach ($fn in $script:faceFileNames) {
        $script:facePaths += (Join-Path (Join-Path $dir '表情_层') "$fn.png")
    }
    $faces = Load-FaceSet
    if ($faces.Length -ge 2) { $chibi.BodyFaces = $faces }

    # 真分层贴片：随换装整套重建（新版本没有表情_贴片 目录就自动回退整身帧）
    Set-ChipPaths $dir
    Reload-Chips

    # 组件底座/发型目录同样随版本重建；v1/v2 没有 v4 光头底时保持 null，Set-Outfit 走整身兜底。
    $script:baseBodyPath = Join-Path $dir 'v4\身体_光头.png'
    $script:baseBody = Load-ArtFile $script:baseBodyPath
    $script:baseFaceDir = Join-Path $dir '表情_底座'
    $script:baseFacePaths = @()
    foreach ($fn in $script:baseFaceFiles) { $script:baseFacePaths += (Join-Path $script:baseFaceDir "$fn.png") }
    $script:baseBlinkPath = Join-Path $script:baseFaceDir '闭眼.png'
    $script:baseFaces = Load-BaseFaces
    $script:baseBlink = Load-ArtFile $script:baseBlinkPath
    $script:hairDir = Join-Path $dir '发件'
    $script:v4HairDir = Join-Path $dir 'v4'
    $script:v5HairDir = Join-Path $dir 'v5'
    $script:v6HairDir = Join-Path $dir 'v6'

    # 切版本即回到原版造型；刷新母版基线引用
    $script:masterBody = $chibi.Body
    $script:masterBlink = $chibi.BodyBlink
    $script:masterFaceChips = $chibi.FaceChips
    $script:masterBodyFaces = $chibi.BodyFaces
    $script:masterBlinkChip = $chibi.BlinkChip
    # 切版本回到默认造型：版本3 组件底座走组件首档，版本1/2 无光头底座走母版整身兜底档
    if ($ver -eq 3) { Set-Outfit 0 } else { Set-Outfit ($script:outfitDefs.Count - 1) }

    # [临时调试] 版本挂载核查：重启后切到各版本，看界面日志里各挂载图宽高
    try {
        $dbgBody = if ($chibi.Body) { "$($chibi.Body.Width)x$($chibi.Body.Height)" } else { 'null' }
        $dbgArt  = if ($chibi.Art)  { "$($chibi.Art.Width)x$($chibi.Art.Height)" } else { 'null' }
        $dbgWing = if ($chibi.WingFrames)  { "$($chibi.WingFrames.Length)帧 idx=$($chibi.WingFrameIdx) $($chibi.WingFrames[0].Width)x$($chibi.WingFrames[0].Height)" } else { 'null' }
        $dbgFace = if ($chibi.BodyFaces)   { "$($chibi.BodyFaces.Length)帧 $($chibi.BodyFaces[0].Width)x$($chibi.BodyFaces[0].Height)" } else { 'null' }
        $dbgAlt  = "ArtAlt=$(if($chibi.ArtAlt){$chibi.ArtAlt.Width.ToString()+'x'+$chibi.ArtAlt.Height}else{'null'}) BodyAlt=$(if($chibi.BodyAlt){$chibi.BodyAlt.Width.ToString()+'x'+$chibi.BodyAlt.Height}else{'null'})"
        Write-DiagFile ("[人物挂载] v$ver Body=$dbgBody Art=$dbgArt Wing=$dbgWing Face=$dbgFace FaceChips=$($chibi.FaceChips -ne $null) Nodes=$($chibi.WingNodesOn) Legacy=$($chibi.LegacyCoords) $dbgAlt")
    } catch { Write-DiagFile "[人物挂载] 读取异常：$_" }

    # 状态归零
    $chibi.ArtAlt = $null
    $chibi.BodyAlt = $null
    $chibi.AltChip = $null
    $script:curExpr = ''
    $chibi.FaceIdx = 0
    $chibi.FaceFrom = 0
    $chibi.FaceMix = 1.0
    $chibi.WingFrameIdx = 0

    # 热重载基线重置，否则下一拍会拿旧戳比新文件，误判成"刚改过"又重载一遍
    $script:artStamp = @{}
    $script:artStamp['art'] = Get-ArtStamp $script:artPath
    $script:artStamp['blink'] = Get-ArtStamp $script:blinkPath
    foreach ($en in @($script:expPath.Keys)) { $script:artStamp["exp_$en"] = Get-ArtStamp $script:expPath[$en] }
    foreach ($en in @($script:expBodyPath.Keys)) { $script:artStamp["expb_$en"] = Get-ArtStamp $script:expBodyPath[$en] }
    $script:faceStamp = @()
    foreach ($p in $script:facePaths) { $script:faceStamp += (Get-ArtStamp $p) }
    $script:chipStamp = Get-ChipStamp

    $chibi.Invalidate()
}

# 人物选择（侧栏下拉）：点开菜单选版本，运行中整套换素材，不重启
$menuVer = New-Object System.Windows.Forms.ContextMenuStrip
$menuVer.ShowImageMargin = $false
$menuVer.Font = New-Object System.Drawing.Font($F_MAIN, 9.5)
$menuVer.Renderer = New-Object Scarlet.DarkMenuRenderer
$menuVer.BackColor = $C_RAIL

$btnVer = New-Object Scarlet.BevelButton
$btnVer.Face = $C_DARK_BTN
$btnVer.Ink = $C_INK
$btnVer.SubInk = $C_GREY
$btnVer.Accent = $C_GOLD
$btnVer.Index = ""
$btnVer.ShowChevron = $true
$btnVer.Size = New-Object System.Drawing.Size((S 316), (S 40))
$btnVer.Location = New-Object System.Drawing.Point((S 14), (S 82))

function Update-VerLabel {
    $t = "v1 · 428 原画"
    if ($script:ArtVer -eq 2) { $t = "v2 · 母版整身" }
    if ($script:ArtVer -eq 3) { $t = "v3 · 组件换装" }
    $btnVer.TextMain = $t
    $btnVer.Invalidate()
}
Update-VerLabel

$verHeader = New-Object System.Windows.Forms.ToolStripMenuItem
$verHeader.Text = "人物版本"
$verHeader.Enabled = $false
[void]$menuVer.Items.Add($verHeader)
[void]$menuVer.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))

$mi1 = New-Object System.Windows.Forms.ToolStripMenuItem
$mi1.Text = "版本 1 · 428 原画（旧版整身）"
$mi1.Add_Click({ Set-ArtVer 1 })
$mi2 = New-Object System.Windows.Forms.ToolStripMenuItem
$mi2.Text = "版本 2 · 母版整身（表情定稿）"
$mi2.Add_Click({ Set-ArtVer 2 })
$mi3 = New-Object System.Windows.Forms.ToolStripMenuItem
$mi3.Text = "版本 3 · 组件换装（实验分层）"
$mi3.Add_Click({ Set-ArtVer 3 })
[void]$menuVer.Items.Add($mi1)
[void]$menuVer.Items.Add($mi2)
[void]$menuVer.Items.Add($mi3)

$btnVer.Add_Click({
    $mi1.Checked = ($script:ArtVer -eq 1)
    $mi2.Checked = ($script:ArtVer -eq 2)
    $mi3.Checked = ($script:ArtVer -eq 3)
    $menuVer.Show($btnVer, 0, ($btnVer.Height + 1))
})
$side.Controls.Add($btnVer)

# 换装按钮（立绘上方第二行）：弹菜单选整身造型，运行中切换不重启
$menuOutfit = New-Object System.Windows.Forms.ContextMenuStrip
$menuOutfit.ShowImageMargin = $false
$menuOutfit.Font = New-Object System.Drawing.Font($F_MAIN, 9.5)
$menuOutfit.Renderer = New-Object Scarlet.DarkMenuRenderer
$menuOutfit.BackColor = $C_RAIL

$btnOutfit = New-Object Scarlet.BevelButton
$btnOutfit.Face = $C_DARK_BTN
$btnOutfit.Ink = $C_INK
$btnOutfit.SubInk = $C_GREY
$btnOutfit.Accent = $C_GOLD
$btnOutfit.Index = ""
$btnOutfit.ShowChevron = $true
$btnOutfit.Size = New-Object System.Drawing.Size((S 316), (S 40))
$btnOutfit.Location = New-Object System.Drawing.Point((S 14), (S 148))

function Update-OutfitLabel {
    $d = $script:outfitDefs[$script:outfitIdx]
    $btnOutfit.TextMain = [string]$d.Name
    $btnOutfit.Invalidate()
}
function Update-OutfitVisibility {
    # 只有带光头底座和 v4/v5/v6 发件体系的版本3显示；v1/v2 头发烤在整身图里，不提供入口。
    $supported = ($script:ArtVer -eq 3 -and $null -ne $script:baseBody)
    $btnOutfit.Visible = $supported
    if ($supported) { Update-OutfitLabel }
}

$script:outfitMenuItems = @()
function New-OutfitItem([int]$idx) {
    $mi = New-Object System.Windows.Forms.ToolStripMenuItem
    $mi.Text = $script:outfitDefs[$idx].Name
    $mi.Tag = $idx
    $mi.Add_Click({ param($s, $e) Set-Outfit ([int]$s.Tag) })
    return $mi
}
$hairHeader = New-Object System.Windows.Forms.ToolStripMenuItem
$hairHeader.Text = "发型 / 造型"
$hairHeader.Enabled = $false
[void]$menuOutfit.Items.Add($hairHeader)
[void]$menuOutfit.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
for ($k = 0; $k -lt $script:outfitDefs.Count; $k++) {
    $script:outfitMenuItems += (New-OutfitItem $k)
    [void]$menuOutfit.Items.Add($script:outfitMenuItems[$k])
}
Update-OutfitLabel
Set-Outfit 0   # 初始化母版基线（身体/贴片/闭眼/发型件），保证启动即挂发件组件
# 上面首档仅组件底座档用；版本1/2 无光头底座，初始化回到母版整身兜底档
if ($ArtVer -ne 3) { Set-Outfit ($script:outfitDefs.Count - 1) }
Update-OutfitVisibility

# [临时调试] 启动挂载核查（启动段执行时 Append-Log 尚未定义，用 Write-ConsoleLine）
try {
    $dbgBody = if ($chibi.Body) { "$($chibi.Body.Width)x$($chibi.Body.Height)" } else { 'null' }
    $dbgArt  = if ($chibi.Art)  { "$($chibi.Art.Width)x$($chibi.Art.Height)" } else { 'null' }
    $dbgWing = if ($chibi.WingFrames)  { "$($chibi.WingFrames.Length)帧 idx=$($chibi.WingFrameIdx) $($chibi.WingFrames[0].Width)x$($chibi.WingFrames[0].Height)" } else { 'null' }
    $dbgFace = if ($chibi.BodyFaces)   { "$($chibi.BodyFaces.Length)帧" } else { 'null' }
    Write-DiagFile ("[调试] 启动 v$ArtVer Body=$dbgBody Art=$dbgArt Wing=$dbgWing Face=$dbgFace FaceChips=$($chibi.FaceChips -ne $null) Nodes=$($chibi.WingNodesOn) Legacy=$($chibi.LegacyCoords)")
} catch { Write-DiagFile "[调试] 启动读取异常：$_" }

$btnOutfit.Add_Click({
    for ($k = 0; $k -lt $script:outfitMenuItems.Count; $k++) {
        $script:outfitMenuItems[$k].Checked = ($k -eq $script:outfitIdx)
    }
    $menuOutfit.Show($btnOutfit, 0, ($btnOutfit.Height + 1))
})
$side.Controls.Add($btnOutfit)


# 气泡留存计时（任务结束后的"完成/异常"提示几秒后自动消失）
$script:badgeEndAt = [DateTime]::MinValue
$script:badgeTimer = New-Object System.Windows.Forms.Timer
$script:badgeTimer.Interval = 400
$script:badgeTimer.add_Tick({
    if ((Get-Date) -ge $script:badgeEndAt) {
        $script:badgeTimer.Stop()
        $chibi.Badge = ""
        $chibi.BadgeUntil = [DateTime]::MinValue
    }
    $chibi.Invalidate()
})

$statusRow = New-Object System.Windows.Forms.Panel
$statusRow.Size = New-Object System.Drawing.Size((S 344), (S 44))
$statusRow.Location = New-Object System.Drawing.Point(0, 776)
$statusRow.BackColor = $C_RAIL
$side.Controls.Add($statusRow)
$statusRow.add_Paint({
    param($s, $e)
    $g = $e.Graphics
    $sc = $script:SC
    $w = $statusRow.Width
    $p = New-Object System.Drawing.Pen $C_LINE, 1
    $g.DrawLine($p, (16*$sc), 0, ($w - (16*$sc)), 0)
    $dot = New-Object System.Drawing.SolidBrush $C_GOLD
    $g.FillEllipse($dot, (20*$sc), (19*$sc), (7*$sc), (7*$sc))
    if ($script:Theme -ne '东方') {
        # 霓虹：状态星芒点缀 + 分隔线端小菱形
        Draw-Star $g (33*$sc) (22.5*$sc) 2.5 ([System.Drawing.Color]::FromArgb(170, 226, 188, 112))
        Draw-Crystal $g (16*$sc) 0 2.5 $C_GOLD
        Draw-Crystal $g ($w - (16*$sc)) 0 2.5 $C_CRIMSON
    }
    $p.Dispose(); $dot.Dispose()
})

$lblState = New-Object System.Windows.Forms.Label
$lblState.Text = "空闲"
$lblState.AutoSize = $true
$lblState.Location = New-Object System.Drawing.Point((S 34), (S 13))
$lblState.ForeColor = $C_GREY
$lblState.Font = New-Object System.Drawing.Font($F_MAIN, 9.5)
$statusRow.Controls.Add($lblState)

# 主工作区
$main = New-Object System.Windows.Forms.Panel

$main.BackColor = $C_BG
$form.Controls.Add($main)
$script:MainForm = $form
$script:MainWorkspace = $main
$main.add_Paint({
    param($s, $e)
    # 主区极淡网点，让大面积黑底有纸面颗粒感
    $e.Graphics.FillRectangle($script:DotBrushSoft, 0, 0, $main.Width, $main.Height)
    if ($script:Theme -ne '东方') {
        # 非东方：叠加极淡斜纹，增强切面质感
        $slCol = if ($script:Theme -eq '暖彩') { [System.Drawing.Color]::FromArgb(14, 178, 118, 192) } else { [System.Drawing.Color]::FromArgb(14, 70, 62, 100) }
        $pSl = New-Object System.Drawing.Pen $slCol, 1
        for ($x = -$main.Height; $x -lt $main.Width; $x += 60) {
            $e.Graphics.DrawLine($pSl, $x, 0, $x + $main.Height, $main.Height)
        }
        $pSl.Dispose()
    }
})

# 主区小标题行
$secHead = New-Object System.Windows.Forms.Panel
$secHead.BackColor = $C_BG
$main.Controls.Add($secHead)
$secHead.add_Paint({
    param($s, $e)
    $g = $e.Graphics
    $sc = $script:SC
    $w = $secHead.Width
    $f = New-Object System.Drawing.Font($F_NUM, 9)
    $b = New-Object System.Drawing.SolidBrush $C_GOLD
    $g.DrawString("EXTRACT", $f, $b, 0, 0)
    $f2 = New-Object System.Drawing.Font($F_MAIN, 8)
    $b2 = New-Object System.Drawing.SolidBrush ($C_GREY)
    $g.DrawString("解压与整理", $f2, $b2, (62*$sc), (2*$sc))
    $p = New-Object System.Drawing.Pen $C_LINE, 1
    $g.DrawLine($p, (112*$sc), (9*$sc), ($w - (4*$sc)), (9*$sc))
    $p.Dispose(); $f.Dispose(); $b.Dispose(); $f2.Dispose(); $b2.Dispose()
})

# 游戏库概览卡：现在主力是游戏，放最上面。统计数字在 Tag 里，刷新时改字并 Invalidate
$libCard = New-Object System.Windows.Forms.Panel
$libCard.BackColor = $C_BG
$libCard.Tag = @{ Stats = ''; Hint = '' }
$main.Controls.Add($libCard)
$libCard.add_Paint({
    param($s, $e)
    $g = $e.Graphics
    $sc = $script:SC
    $w = $s.Width
    $h = $s.Height
    if ($script:Theme -eq '东方') { $mtR=58;$mtG=58;$mtB=66; $mmR=34;$mmG=34;$mmB=40; $mbR=28;$mbG=28;$mbB=34 }
    else { $mtR=78;$mtG=62;$mtB=80; $mmR=40;$mmG=29;$mmB=44; $mbR=33;$mbG=24;$mbB=36 }
    $mt=[System.Drawing.Color]::FromArgb($mtR,$mtG,$mtB)
    $mm=[System.Drawing.Color]::FromArgb($mmR,$mmG,$mmB)
    $mb=[System.Drawing.Color]::FromArgb($mbR,$mbG,$mbB)
    $fb=[System.Drawing.RectangleF]::new(0,0,$w,$h)
    $cb=[System.Drawing.Drawing2D.ColorBlend]::new(3)
    $cb.Colors=@($mt,$mm,$mb)
    $cb.Positions=@(0.0,0.55,1.0)
    $lg=[System.Drawing.Drawing2D.LinearGradientBrush]::new($fb,$mm,$mm,[System.Drawing.Drawing2D.LinearGradientMode]::Vertical)
    $lg.InterpolationColors=$cb
    $g.FillRectangle($lg,0,0,$w,$h); $lg.Dispose()
    # 顶部锐亮线
    $h1=[System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(205,255,243,226))
    $g.FillRectangle($h1,6,1,($w-34),1); $h1.Dispose()
    # 暗金边
    $edgeCol=[System.Drawing.Color]::FromArgb(150,92,70,44)
    $p=[System.Drawing.Pen]::new($edgeCol,1.2)
    $g.DrawRectangle($p,0,0,$w-1,$h-1); $p.Dispose()
    # 左侧霓虹紫竖条，标识主功能区
    $gp=[System.Drawing.SolidBrush]::new($C_NEON)
    $g.FillRectangle($gp,0,10,3,($h-20)); $gp.Dispose()
    $fNum = New-Object System.Drawing.Font($F_NUM, 8.5)
    $bNum = New-Object System.Drawing.SolidBrush $C_GOLD
    $g.DrawString("GAME LIBRARY", $fNum, $bNum, 20, 9)
    if ($script:Theme -ne '东方') {
        $tsz = $g.MeasureString("GAME LIBRARY", $fNum)
        Draw-GemCluster $g (20 + $tsz.Width + 12) 13 $script:SC
        Draw-Star $g (20 + $tsz.Width + 24) 13 2.5 ([System.Drawing.Color]::FromArgb(150, 214, 76, 104))
    }
    $fBig = New-Object System.Drawing.Font($F_MAIN, 15, [System.Drawing.FontStyle]::Bold)
    $bBig = New-Object System.Drawing.SolidBrush $C_INK
    $neonNow = ($script:Theme -ne '东方')
    Draw-GlowText $g "游戏库" 18 24 $fBig $bBig ([System.Drawing.Color]::FromArgb(226, 188, 112)) $neonNow
    $fS = New-Object System.Drawing.Font($F_MAIN, 9)
    $bS = New-Object System.Drawing.SolidBrush $C_GREY
    $g.DrawString([string]$s.Tag.Stats, $fS, $bS, 20, 60)
    if ([string]$s.Tag.Hint) {
        $bH = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(128, 122, 150))
        $fH = New-Object System.Drawing.Font($F_MAIN, 8)
        $g.DrawString([string]$s.Tag.Hint, $fH, $bH, 20, 80)
        $bH.Dispose(); $fH.Dispose()
    }
    $fNum.Dispose(); $bNum.Dispose(); $fBig.Dispose(); $bBig.Dispose(); $fS.Dispose(); $bS.Dispose()
})

# 任务大砖 2×2
$grid = New-Object System.Windows.Forms.Panel
$grid.Height = (S 206)
$grid.BackColor = $C_BG
$main.Controls.Add($grid)

$icons = @{ 'T01' = 'folder-search'; 'T02' = 'archive-restore'; 'T03' = 'folder-tree'; 'T04' = 'play' }
$iconsOld = @{ 'T01' = 'Folder'; 'T02' = 'Box'; 'T03' = 'Cube'; 'T04' = 'Play' }
$subs  = @{ 'T01' = 'FILE SEARCH'; 'T02' = 'EXTRACT'; 'T03' = 'STRUCTURE'; 'T04' = 'LAUNCH TEST' }
function Get-TaskPalette {
    if ($script:Theme -eq '东方') {
        return @{
            ''       = @{ Back = [System.Drawing.Color]::FromArgb(20, 20, 24); Ink = [System.Drawing.Color]::FromArgb(232, 234, 241); Sub = [System.Drawing.Color]::FromArgb(138, 144, 156); Acc = [System.Drawing.Color]::Empty }
            'Safe'   = @{ Back = [System.Drawing.Color]::FromArgb(20, 20, 24); Ink = [System.Drawing.Color]::FromArgb(232, 234, 241); Sub = [System.Drawing.Color]::FromArgb(138, 144, 156); Acc = [System.Drawing.Color]::Empty }
            'Warn'   = @{ Back = [System.Drawing.Color]::FromArgb(21, 20, 24); Ink = [System.Drawing.Color]::FromArgb(228, 216, 212); Sub = [System.Drawing.Color]::FromArgb(158, 132, 128); Acc = [System.Drawing.Color]::FromArgb(132, 68, 66) }
            'Danger' = @{ Back = [System.Drawing.Color]::FromArgb(23, 20, 25); Ink = [System.Drawing.Color]::FromArgb(232, 218, 214); Sub = [System.Drawing.Color]::FromArgb(160, 134, 130); Acc = [System.Drawing.Color]::FromArgb(148, 74, 70) }
        }
    } else {
        return @{
            ''       = @{ Back = $C_PANEL; Ink = $C_INK; Sub = $C_GREY; Acc = [System.Drawing.Color]::Empty }
            'Safe'   = @{ Back = $C_PANEL; Ink = $C_INK; Sub = $C_GREY; Acc = [System.Drawing.Color]::Empty }
            'Warn'   = @{ Back = [System.Drawing.Color]::FromArgb(34, 24, 40); Ink = [System.Drawing.Color]::FromArgb(232, 222, 230); Sub = [System.Drawing.Color]::FromArgb(170, 140, 160); Acc = [System.Drawing.Color]::FromArgb(150, 80, 140) }
            'Danger' = @{ Back = [System.Drawing.Color]::FromArgb(36, 22, 36); Ink = [System.Drawing.Color]::FromArgb(234, 220, 226); Sub = [System.Drawing.Color]::FromArgb(172, 138, 150); Acc = [System.Drawing.Color]::FromArgb(176, 70, 120) }
        }
    }
}
$palette = Get-TaskPalette

$idx = 0
foreach ($t in $script:tasks) {
    $b = New-Object Scarlet.BevelButton
    $b.TextMain = $t.Name
    $b.TextSub = [string]$subs[[string]$t.Id]
    if (-not $b.TextSub) { $b.TextSub = '' }
    $b.Index = ("0{0}" -f ($idx + 1))
    $iconName = [string]$icons[[string]$t.Id]
    $oldIcon = [string]$iconsOld[[string]$t.Id]
    if ($oldIcon) { $b.Icon = [Scarlet.BtnIcon]$oldIcon }   # 手绘兜底
    if ($iconName) { Set-BtnIcon $b $iconName }             # 有 Lucide 素材则覆盖为字形
    $c = $palette[[string]$t.Accent]
    if (-not $c) { $c = $palette[''] }
    $b.Face = $c.Back
    $b.Ink = $c.Ink
    $b.SubInk = $c.Sub
    $b.IndexInk = $C_GOLD
    $b.Accent = $c.Acc
    $b.Tag = $t
    $gemTagMap = @{ 'T01'='search'; 'T02'='extract'; 'T03'='structure'; 'T04'='test' }
    $b.GemTag = [string]$gemTagMap[[string]$t.Id]
    $grid.Controls.Add($b)
    $script:btnMap[$t.Id] = $b
    $idx++
}

function Update-LibCard {
    $c = Get-StateCache
    $tot = 0; $zh = 0; $pend = 0; $hit = 0
    foreach ($k in $c.Keys) {
        $v = $c[$k]
        $tot++
        # 没体检过的条目没有 Lang 字段，别跳过——那正是「待处理」的大头
        $lg = ''
        if ($null -ne $v.PSObject.Properties['Lang']) { $lg = [string]$v.Lang }
        if ($lg -eq '已是中文') { $zh++ } else { $pend++ }
        if ($null -ne $v.PSObject.Properties['Patch'] -and [string]$v.Patch -eq '1') { $hit++ }
    }
    if ($tot -eq 0) {
        $libCard.Tag.Stats = "还没有游戏数据 —— 先点下面「④ 启动测试」跑一次预演"
        $libCard.Tag.Hint = ""
    } else {
        $libCard.Tag.Stats = "共 $tot 部    已汉化 $zh    待处理 $pend    2DFan 有现成补丁 $hit"
        $libCard.Tag.Hint = "欧美 SLG 2DFan 不收录，补丁列显示「—」不代表没汉化，要去 F95zone"
    }
    $libCard.Invalidate()
}

function Layout-All {
    $w = $form.ClientSize.Width
    $h = $form.ClientSize.Height
    if ($w -lt (S 800) -or $h -lt (S 600)) { return }
    $tb.SetBounds(0, 0, $w, (S 40))
    $top.SetBounds(0, (S 40), $w, (S 54))
    # UI 风格：立绘版留 344 侧栏；简洁版把侧栏整个收起，主区吃满宽
    $sideW = (S 344)
    if ([string]$script:UiStyle -eq '简洁') { $sideW = 0 }
    $side.SetBounds(0, (S 94), $sideW, ($h - (S 94)))
    $side.Visible = ($sideW -gt 0)
    $main.SetBounds($sideW, (S 94), ($w - $sideW), ($h - (S 94)))

    $txtRoot.Width = $w - (S 122) - (S 262) - (S 48)
    $txtRoot.Location = New-Object System.Drawing.Point(((S 122) + (S 34)), (S 14))
    $btnOpenOut.SetBounds(($w - (S 140)), (S 9), (S 126), (S 34))
    $btnBrowse.SetBounds(($w - (S 252)), (S 9), (S 100), (S 34))

    # 侧栏纵向节奏：品牌金线 → 版本小标题/下拉 →（仅 v3）装扮小标题/下拉 → 立绘 → 台词提示卡 → 状态行。
    $sh = $side.Height
    $labelH = (S 14)
    $btnH = (S 40)
    $verLabelTop = (S 64)
    $btnTop = $verLabelTop + $labelH + (S 4)
    # 装扮槽位始终保留同样高度：v1/v2 不显示控件，但立绘框顶边不随版本上下跳。
    $outfitVisible = ($script:ArtVer -eq 3 -and $null -ne $script:baseBody)
    $outLabelTop = $btnTop + $btnH + (S 10)
    $outfitTop = $outLabelTop + $labelH + (S 4)
    $chibiTop = $outfitTop + $btnH + (S 16)
    if ($null -ne $btnOutfit) {
        $btnOutfit.Visible = $outfitVisible
        if ($outfitVisible) { $btnOutfit.SetBounds((S 14), $outfitTop, (S 316), $btnH) }
    }

    $statusH = (S 44)
    $cardH = (S 76)
    $cardGap = (S 12)
    $chibiToCardGap = (S 12)
    $chibiH = [Math]::Max((S 200), ($sh - $chibiTop - $statusH - $cardGap - $cardH - $chibiToCardGap))
    $chibi.SetBounds((S 14), $chibiTop, (S 316), $chibiH)
    $btnVer.SetBounds((S 14), $btnTop, (S 316), $btnH)

    $cardTop = $chibiTop + $chibiH + $chibiToCardGap
    $script:dialogRect = New-Object System.Drawing.Rectangle((S 14), $cardTop, (S 316), $cardH)
    $statusRow.SetBounds(0, ($sh - $statusH), (S 344), $statusH)
    $side.Invalidate()


    $mw = $main.ClientSize.Width
    $mh = $main.ClientSize.Height

    $n = $script:btnMap.Count
    if ($script:Theme -eq '东方') {
        # 老式原版：4 列窄砖
        $cols = 4; $ch = (S 64); $gap = (S 12)
    } else {
        # 现在新版：2×2 大卡
        $cols = 2; $ch = (S 96); $gap = (S 14)
    }
    $rows = if ($n -gt 0) { [int][math]::Ceiling($n / $cols) } else { 1 }
    # 游戏库卡占最上面，解压的 4 个砖退成一行小键
    $libCard.SetBounds((S 18), (S 12), ($mw - (S 36)), (S 104))
    $secHead.Visible = $false
    $grid.SetBounds((S 18), ($libCard.Bottom + (S 14)), ($mw - (S 36)), ($rows * ($ch + $gap) - $gap))
    $toolsTop = $grid.Bottom + (S 18)
    if ($null -ne $bar -and $bar.Visible) {
        $bar.SetBounds((S 18), ($grid.Bottom + (S 16)), ($mw - (S 36)), (S 12))
        $toolsTop = $bar.Bottom + (S 14)
    }
    $tools.SetBounds((S 18), $toolsTop, ($mw - (S 36)), (S 36))
    if ($null -ne $btnLog) { $btnLog.SetBounds((S 610), 0, (S 112), (S 36)) }

    if ($null -ne $logWrap) {
        if ($script:LogClosed) {
            $logWrap.Visible = $false
        }
        else {
            $logWrap.Visible = $true
            $logHeaderH = S 40
            $logTop = $tools.Top + $tools.Height + (S 16)
            $logH = if ($script:LogCollapsed) {
                $logHeaderH
            } else {
                $mh - $logTop - (S 18)
            }
            $logWrap.SetBounds((S 18), $logTop, ($mw - (S 36)), $logH)
            $log.Visible = -not $script:LogCollapsed
            if ($null -ne $logStatus) { $logStatus.Visible = -not $script:LogCollapsed }
            if (-not $script:LogCollapsed) {
                $log.SetBounds((S 16), (S 48), ($logWrap.Width - (S 32)), ($logWrap.Height - (S 84)))
                if ($null -ne $logStatus) {
                    $logStatus.SetBounds((S 18), ($logWrap.Height - (S 25)), ($logWrap.Width - (S 36)), (S 18))
                }
            }
            try { Update-LogWatermark } catch { }
            if ($null -ne $btnLogDetail) {
                $btnLogDetail.SetBounds(($logWrap.Width - (S 194)), (S 8), (S 76), (S 24))
            }
            if ($null -ne $btnLogFold) {
                $btnLogFold.SetBounds(($logWrap.Width - (S 112)), (S 8), (S 66), (S 24))
            }
            if ($null -ne $btnLogClose) {
                $btnLogClose.SetBounds(($logWrap.Width - (S 38)), (S 8), (S 24), (S 24))
            }
            $logWrap.Invalidate()
        }
    }

    $cw = [int](($grid.ClientSize.Width - $gap * ($cols - 1)) / $cols)
    $i = 0
    foreach ($t in $script:tasks) {
        $b = $script:btnMap[[string]$t.Id]
        $x = ($i % $cols) * ($cw + $gap)
        $y = [int][math]::Floor($i / $cols) * ($ch + $gap)
        $b.Size = New-Object System.Drawing.Size($cw, $ch)
        $b.Location = New-Object System.Drawing.Point($x, $y)
        $i++
    }

    # 游戏库卡右侧三个主入口，右对齐
    $libW = $libCard.Width
    $btnSites.SetBounds(($libW - (S 96)), (S 38), (S 88), (S 48))
    $btnFind.SetBounds(($libW - (S 96) - (S 10) - (S 116)), (S 38), (S 116), (S 48))
    $btnGames.SetBounds(($libW - (S 96) - (S 10) - (S 116) - (S 10) - (S 148)), (S 38), (S 148), (S 48))

    $btnReport.SetBounds(0, 0, (S 118), (S 36))
    $btnClean.SetBounds((S 130), 0, (S 118), (S 36))
    $btnStop.SetBounds((S 260), 0, (S 96), (S 36))
    $btnProxy.SetBounds((S 368), 0, (S 100), (S 36))
    $btnUi.SetBounds((S 480), 0, (S 118), (S 36))
}

# 进度条
$bar = New-Object Scarlet.FlatProgress
$bar.Height = (S 12)
$bar.Margin = New-Object System.Windows.Forms.Padding(0, 4, 0, 8)
$bar.Visible = $false
$main.Controls.Add($bar)

# 工具小键行
$tools = New-Object System.Windows.Forms.Panel
$tools.Height = (S 62)
$tools.BackColor = $C_BG
$main.Controls.Add($tools)

function New-ToolButton([string]$text, [string]$icon, [System.Drawing.Color]$face, [System.Drawing.Color]$ink, [int]$w, [int]$x, $parent = $null, [string]$gemTag = "") {
    if ($null -eq $parent) { $parent = $tools }
    $b = New-Object Scarlet.BevelButton
    $b.TextMain = $text
    $b.Icon = [Scarlet.BtnIcon]$icon
    $b.Face = $face
    $b.Ink = $ink
    $b.SubInk = $C_GREY
    $b.GemTag = $gemTag
    $b.Size = New-Object System.Drawing.Size((S $w), (S 42))
    $b.Location = New-Object System.Drawing.Point($x, 4)
    $parent.Controls.Add($b)
    return $b
}

$btnGames  = New-ToolButton "游戏列表" 'List'  $C_DARK_BTN ($C_INK) 148 0 $libCard 'search'
$btnReport = New-ToolButton "最新结果" 'Doc'   $C_DARK_BTN ($C_INK) 120 0 $null 'report'
$btnClean  = New-ToolButton "清理输出" 'Clean' $C_DARK_BTN ($C_INK) 120 132 $null 'clean'
$btnStop   = New-ToolButton "停止"     'Stop'  $C_DARK_BTN ($C_INK) 100 264 $null 'stop'
$btnProxy  = New-ToolButton "加速器"   'None'  $C_DARK_BTN ($C_INK) 104 376 $null 'accel'
$btnUi     = New-ToolButton ("皮肤：" + $script:Theme) 'None'  $C_DARK_BTN ($C_INK) 118 492 $null 'skin'
$btnLog    = New-ToolButton "隐藏日志" 'Doc'   $C_DARK_BTN ($C_INK) 112 622 $null 'log'
$btnFind   = New-ToolButton "找游戏"   'Folder' $C_DARK_BTN ($C_INK) 116 0 $libCard 'search'
$btnSites  = New-ToolButton "网站"     'List'   $C_DARK_BTN ($C_INK) 88 0 $libCard 'site'
$btnStop.Enabled = $false

# 工具键配色随主题；游戏列表是主入口用金/紫强调，其余中性灰
function Set-ToolButtonsTheme {
    if ($script:Theme -eq '东方') {
        $btnGames.Face    = [System.Drawing.Color]::FromArgb(32, 28, 22)
        $btnGames.Accent  = [System.Drawing.Color]::FromArgb(196, 158, 84)
        $btnReport.Accent = [System.Drawing.Color]::FromArgb(110, 117, 131)
        $btnClean.Accent  = [System.Drawing.Color]::FromArgb(110, 117, 131)
        $btnStop.Accent   = [System.Drawing.Color]::FromArgb(150, 44, 52)
        $btnProxy.Accent  = [System.Drawing.Color]::FromArgb(110, 117, 131)
        $btnUi.Accent     = [System.Drawing.Color]::FromArgb(140, 120, 78)
        $btnLog.Accent    = [System.Drawing.Color]::FromArgb(110, 117, 131)
        $btnFind.Accent   = [System.Drawing.Color]::FromArgb(150, 120, 60)
        $btnSites.Accent  = [System.Drawing.Color]::FromArgb(110, 117, 131)
        $btnStop.Face     = [System.Drawing.Color]::FromArgb(26, 21, 24)
        $btnStop.Ink      = [System.Drawing.Color]::FromArgb(180, 156, 160)
    } else {
        $btnGames.Face    = [System.Drawing.Color]::FromArgb(36, 30, 54)
        $btnGames.Accent  = $C_NEON
        $btnReport.Accent = [System.Drawing.Color]::FromArgb(120, 112, 160)
        $btnClean.Accent  = [System.Drawing.Color]::FromArgb(120, 112, 160)
        $btnStop.Accent   = $C_CRIMSON
        $btnProxy.Accent  = [System.Drawing.Color]::FromArgb(120, 112, 160)
        $btnUi.Accent     = [System.Drawing.Color]::FromArgb(140, 120, 180)
        $btnLog.Accent    = [System.Drawing.Color]::FromArgb(120, 112, 160)
        $btnFind.Accent   = $C_NEON2
        $btnSites.Accent  = [System.Drawing.Color]::FromArgb(120, 112, 160)
        $btnStop.Face     = [System.Drawing.Color]::FromArgb(36, 22, 32)
        $btnStop.Ink      = [System.Drawing.Color]::FromArgb(222, 152, 176)
    }
    foreach ($b in @($btnGames, $btnReport, $btnClean, $btnProxy, $btnUi, $btnLog, $btnFind, $btnSites)) {
        $b.Face = if ($b -eq $btnGames) { $b.Face } else { $C_DARK_BTN }
        $b.Ink  = $C_INK
        $b.SubInk = $C_GREY
    }
}
Set-ToolButtonsTheme

# 图标接入：Lucide 字形替换原手绘图标
Set-BtnIcon $btnBrowse  'folder-search'
Set-BtnIcon $btnOpenOut 'folder-open'
Set-BtnIcon $btnVer     'git-branch'
Set-BtnIcon $btnGames   'list'
Set-BtnIcon $btnReport  'file-spreadsheet'
Set-BtnIcon $btnClean   'trash-2'
Set-BtnIcon $btnStop    'square'
Set-BtnIcon $btnProxy   'zap'
Set-BtnIcon $btnLog     'file-text'
Set-BtnIcon $btnFind    'search'
Set-BtnIcon $btnSites   'globe'
Set-BtnIcon $btnUi      'layers'

# 界面按钮：弹出菜单选择皮肤主题（霓虹 / 东方）；选中后就地换肤，不退出程序。
function Reapply-ThemeControls {
    $form.BackColor = $C_BG
    if ($libCard) { $libCard.BackColor = $C_BG }
    if ($grid) { $grid.BackColor = $C_BG }
    Set-TitleBarTheme
    Set-ToolButtonsTheme
    $pal = Get-TaskPalette
    foreach ($t in $script:tasks) {
        $b = $script:btnMap[[string]$t.Id]
        if (-not $b) { continue }
        $c = $pal[[string]$t.Accent]; if (-not $c) { $c = $pal[''] }
        $b.Face = $c.Back
        $b.Ink = $c.Ink
        $b.SubInk = $c.Sub
        $b.IndexInk = $C_GOLD
        $b.Accent = $c.Acc
    }
    if ($btnVer) { $btnVer.Accent = $C_GOLD }
    if ($menuUi) { $menuUi.BackColor = $C_RAIL }
    if ($logWrap) {
        $logWrap.BackColor = $C_PANEL
        $log.BackColor = $C_LOG
        $logWrap.Invalidate()
    }
    Layout-All
    try { Update-LibCard } catch { }
    $form.Invalidate()
}

$menuUi = New-Object System.Windows.Forms.ContextMenuStrip
$menuUi.ShowImageMargin = $false
$menuUi.Font = New-Object System.Drawing.Font($F_MAIN, 9.5)
$menuUi.Renderer = New-Object Scarlet.DarkMenuRenderer
$menuUi.BackColor = $C_RAIL
$miTheme = [ordered]@{}
foreach ($tn in $script:ThemeNames) {
    $mi = New-Object System.Windows.Forms.ToolStripMenuItem
    $mi.Text = $tn
    $mi.Add_Click({
        param($s, $e)
        $pick = [string]$s.Text
        if ($pick -ne $script:Theme) {
            $script:Theme = $pick
            Save-UiStyle
            Apply-Theme
            Reapply-ThemeControls
        }
        $btnUi.TextMain = "皮肤：" + $script:Theme
        $btnUi.Invalidate()
        try { Append-Log ("皮肤已切换为：" + $script:Theme) } catch { }
    })
    [void]$menuUi.Items.Add($mi)
    $miTheme[$tn] = $mi
}
$btnUi.TextMain = "皮肤：" + $script:Theme
$btnUi.Add_Click({
    foreach ($tn in $script:ThemeNames) { $miTheme[$tn].Checked = ($tn -eq $script:Theme) }
    $menuUi.Show($btnUi, 0, ($btnUi.Height + 1))
})

# 日志区：统一卡片头 + 可收起/关闭；关闭后由工具行“显示日志”恢复。
$script:LogCollapsed = $false
$script:LogClosed = $false
$logWrap = New-Object System.Windows.Forms.Panel
$logWrap.BackColor = $C_PANEL
$main.Controls.Add($logWrap)
$logWrap.add_Paint({
    param($s, $e)
    $g = $e.Graphics
    $sc = [double]$script:SC
    $w = $s.Width
    $h = $s.Height
    $headerH = [int](40 * $sc)
    $isCollapsed = [bool]$script:LogCollapsed

    # 日志是辅助信息区：使用低对比渐变、细边线和弱化标识，不与主卡片抢视觉。
    if ($script:Theme -eq '东方') {
        $mt = [System.Drawing.Color]::FromArgb(31, 31, 38)
        $mm = [System.Drawing.Color]::FromArgb(24, 24, 30)
        $mb = [System.Drawing.Color]::FromArgb(21, 21, 27)
        $accent = [System.Drawing.Color]::FromArgb(95, $C_CRIMSON.R, $C_CRIMSON.G, $C_CRIMSON.B)
    } else {
        $mt = [System.Drawing.Color]::FromArgb(34, 29, 40)
        $mm = [System.Drawing.Color]::FromArgb(27, 23, 33)
        $mb = [System.Drawing.Color]::FromArgb(24, 21, 29)
        $accent = [System.Drawing.Color]::FromArgb(92, $C_NEON.R, $C_NEON.G, $C_NEON.B)
    }
    $cardRect = New-Object System.Drawing.RectangleF(0, 0, $w, $h)
    $blend = New-Object System.Drawing.Drawing2D.ColorBlend(3)
    $blend.Colors = @($mt, $mm, $mb)
    $blend.Positions = @(0.0, 0.55, 1.0)
    $cardBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush($cardRect, $mm, $mm, [System.Drawing.Drawing2D.LinearGradientMode]::Vertical)
    $cardBrush.InterpolationColors = $blend
    $g.FillRectangle($cardBrush, 0, 0, $w, $h)
    $cardBrush.Dispose()

    if (-not $isCollapsed -and $h -gt $headerH) {
        $bodyBrush = New-Object System.Drawing.SolidBrush($C_LOG)
        $g.FillRectangle($bodyBrush, 1, $headerH, ($w - 2), ($h - $headerH - 1))
        $bodyBrush.Dispose()
    }

    $hiBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(38, 255, 243, 226))
    $g.FillRectangle($hiBrush, 6, 1, ($w - 34), 1)
    $hiBrush.Dispose()

    $borderPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(72, $C_LINE.R, $C_LINE.G, $C_LINE.B), 1)
    $g.DrawRectangle($borderPen, 0, 0, ($w - 1), ($h - 1))
    $borderPen.Dispose()

    $accentBrush = New-Object System.Drawing.SolidBrush($accent)
    $g.FillRectangle($accentBrush, 0, [int](13 * $sc), 2, [int](14 * $sc))
    $accentBrush.Dispose()

    $titleFont = New-Object System.Drawing.Font($F_MAIN, 9.4, [System.Drawing.FontStyle]::Bold)
    $titleColor = [System.Drawing.Color]::FromArgb(214, $C_INK.R, $C_INK.G, $C_INK.B)
    $titleBrush = New-Object System.Drawing.SolidBrush($titleColor)
    $titleY = [single](11 * $sc)
    $g.DrawString('运行日志', $titleFont, $titleBrush, [single](18 * $sc), $titleY)
    $titleSize = $g.MeasureString('运行日志', $titleFont)
    $titleFont.Dispose()
    $titleBrush.Dispose()

    $numFont = New-Object System.Drawing.Font($F_NUM, 7.1)
    $numColor = [System.Drawing.Color]::FromArgb(118, $C_GOLD.R, $C_GOLD.G, $C_GOLD.B)
    $numBrush = New-Object System.Drawing.SolidBrush($numColor)
    $g.DrawString('RUNTIME LOG', $numFont, $numBrush, [single]((18 * $sc) + $titleSize.Width + (9 * $sc)), [single](14 * $sc))
    $numFont.Dispose()
    $numBrush.Dispose()

    $sepPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(48, $C_LINE.R, $C_LINE.G, $C_LINE.B), 1)
    $g.DrawLine($sepPen, [int](12 * $sc), ($headerH - 1), ($w - [int](12 * $sc)), ($headerH - 1))
    $sepPen.Dispose()

    if (-not $isCollapsed -and $h -gt ($headerH + 50)) {
        $innerPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(30, $C_LINE.R, $C_LINE.G, $C_LINE.B), 1)
        $g.DrawRectangle($innerPen, [int](12 * $sc), ($headerH + 4), ($w - [int](24 * $sc) - 1), ($h - $headerH - [int](36 * $sc) - 1))
        $innerPen.Dispose()

        $footY = $h - [int](28 * $sc)
        $footPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(34, $C_LINE.R, $C_LINE.G, $C_LINE.B), 1)
        $g.DrawLine($footPen, [int](14 * $sc), $footY, ($w - [int](14 * $sc)), $footY)
        $footPen.Dispose()
    }

    # 极弱四角折线：只在边缘补一点功能卡的几何语言，不抢正文。
    $cornerCol = if ($script:Theme -eq '东方') { $C_GOLD } else { $C_NEON2 }
    $cornerPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(58, $cornerCol.R, $cornerCol.G, $cornerCol.B), 1)
    $m = [int](5 * $sc); $L = [int](9 * $sc)
    $g.DrawLine($cornerPen, $m, ($m + $L), $m, $m); $g.DrawLine($cornerPen, $m, $m, ($m + $L), $m)
    $g.DrawLine($cornerPen, ($w - $m - $L), $m, ($w - $m), $m); $g.DrawLine($cornerPen, ($w - $m), $m, ($w - $m), ($m + $L))
    $g.DrawLine($cornerPen, $m, ($h - $m - $L), $m, ($h - $m)); $g.DrawLine($cornerPen, $m, ($h - $m), ($m + $L), ($h - $m))
    $g.DrawLine($cornerPen, ($w - $m - $L), ($h - $m), ($w - $m), ($h - $m)); $g.DrawLine($cornerPen, ($w - $m), ($h - $m - $L), ($w - $m), ($h - $m))
    $cornerPen.Dispose()
})

function New-LogHeaderButton([string]$text, [int]$width) {
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $text
    $lbl.Font = New-Object System.Drawing.Font($F_MAIN, 9.0)
    $lbl.ForeColor = $C_GREY
    $lbl.BackColor = [System.Drawing.Color]::Transparent
    $lbl.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lbl.Cursor = [System.Windows.Forms.Cursors]::Hand
    $lbl.Size = New-Object System.Drawing.Size((S $width), (S 24))
    $logWrap.Controls.Add($lbl)
    return $lbl
}

$btnLogDetail = New-LogHeaderButton "简洁模式" 76
$btnLogFold = New-LogHeaderButton "收起" 66
$btnLogClose = New-LogHeaderButton "×" 24
$btnLogClose.Font = New-Object System.Drawing.Font($F_MAIN, 12.0)

$btnLogDetail.add_MouseEnter({ param($s, $e) $s.ForeColor = $C_GOLD })
$btnLogDetail.add_MouseLeave({
    param($s, $e)
    $s.ForeColor = if ($script:LogVerbose) { $C_GOLD } else { $C_GREY }
})
$btnLogFold.add_MouseEnter({ param($s, $e) $s.ForeColor = $C_GOLD })
$btnLogFold.add_MouseLeave({ param($s, $e) $s.ForeColor = $C_GREY })
$btnLogClose.add_MouseEnter({ param($s, $e) $s.ForeColor = $C_CRIMSON })
$btnLogClose.add_MouseLeave({ param($s, $e) $s.ForeColor = $C_GREY })

$log = New-Object Scarlet.LogListBox
$log.Location = New-Object System.Drawing.Point((S 16), (S 48))
$log.Size = New-Object System.Drawing.Size(($logWrap.Width - (S 32)), ($logWrap.Height - (S 84)))
$log.ReadOnly = $true
$log.BackColor = $C_LOG
$log.ForeColor = [System.Drawing.Color]::FromArgb(232, 230, 242)
$log.Font = New-Object System.Drawing.Font($F_MAIN, 13.25, [System.Drawing.FontStyle]::Regular)
$log.BorderStyle = "None"
$log.WordWrap = $false
$logWrap.Controls.Add($log)

# 日志水印由自绘 ListBox 按视口绘制在文字下层。
$script:LogWatermarkImage = $null
$script:LogWatermarkAspect = 7.36
$script:LogStatusKind = 'idle'
$logWatermarkPath = Join-Path $ArtDir "装饰\日志空闲晶枝.png"
$logWatermarkBmp = Load-ArtFile $logWatermarkPath
if ($null -ne $logWatermarkBmp) {
    $script:LogWatermarkImage = $logWatermarkBmp
    if ($logWatermarkBmp.Height -gt 0) {
        $script:LogWatermarkAspect = [double]$logWatermarkBmp.Width / [double]$logWatermarkBmp.Height
    }
    $log.WatermarkImage = $logWatermarkBmp
    $log.WatermarkOpacity = 0.26
}

$logStatus = New-Object System.Windows.Forms.Label
$logStatus.Text = "● 等待任务"
$logStatus.Font = New-Object System.Drawing.Font($F_MAIN, 8.6, [System.Drawing.FontStyle]::Regular)
$logStatus.ForeColor = $C_GREY
$logStatus.BackColor = [System.Drawing.Color]::Transparent
$logStatus.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
$logStatus.Location = New-Object System.Drawing.Point((S 18), (S 400))
$logStatus.Size = New-Object System.Drawing.Size((S 300), (S 18))
$logWrap.Controls.Add($logStatus)

function Update-LogWatermark {
    if ($null -eq $log -or $null -eq $script:LogWatermarkImage) { return }

    $show = $false
    try {
        $lineCount = 0
        if ($null -ne $log.Lines) { $lineCount = @($log.Lines).Count }

        # 不按简洁/详细模式隐藏；只在任务运行、异常状态或日志已接近铺满可视区时关闭。
        $itemH = [Math]::Max((S 22), [int]$log.ItemHeight)
        $visibleLineCapacity = [Math]::Max(4, [int](($log.ClientSize.Height - (S 12)) / $itemH))
        $idleLineLimit = [Math]::Min(8, ($visibleLineCapacity - 2))

        $canShow = (-not $script:LogClosed) -and
                   (-not $script:LogCollapsed) -and
                   (-not $script:running) -and
                   ($script:LogStatusKind -eq 'idle' -or $script:LogStatusKind -eq 'ok') -and
                   ($lineCount -le $idleLineLimit)

        if ($canShow -and $log.ClientSize.Width -ge (S 430) -and $log.ClientSize.Height -ge (S 170)) {
            $wmW = [int][Math]::Min((S 540), ($log.ClientSize.Width * 0.62))
            $wmH = [int]($wmW / [double]$script:LogWatermarkAspect)
            $wmX = [int](($log.ClientSize.Width - $wmW) / 2)
            $wmY = $log.ClientSize.Height - $wmH - (S 24)

            if ($wmY -ge (S 58)) {
                $log.WatermarkBounds = New-Object System.Drawing.Rectangle $wmX, $wmY, $wmW, $wmH
                $show = $true
            }
        }
    } catch {
        $show = $false
    }

    $log.WatermarkVisible = $show
    $log.Invalidate()
}

function Update-LogStatus([string]$state = 'idle') {
    $script:LogStatusKind = $state
    if ($null -eq $logStatus) { return }
    switch ($state) {
        'run' {
            $logStatus.Text = "● 正在执行任务"
            $logStatus.ForeColor = $C_GOLD
        }
        'ok' {
            $logStatus.Text = "● 任务完成"
            $logStatus.ForeColor = $C_NEON2
        }
        'err' {
            $logStatus.Text = "● 需要注意"
            $logStatus.ForeColor = $C_CRIMSON
        }
        'stop' {
            $logStatus.Text = "● 已停止"
            $logStatus.ForeColor = $C_GREY
        }
        default {
            $logStatus.Text = "● 等待任务"
            $logStatus.ForeColor = $C_GREY
        }
    }
    try { Update-LogWatermark } catch { }
}

function Update-LogChrome {
    if ($null -ne $btnLogDetail) {
        $btnLogDetail.Text = if ($script:LogVerbose) { "详细模式" } else { "简洁模式" }
        $btnLogDetail.ForeColor = if ($script:LogVerbose) { $C_GOLD } else { $C_GREY }
    }
    if ($null -ne $btnLogFold) {
        $btnLogFold.Text = if ($script:LogCollapsed) { "展开" } else { "收起" }
    }
    if ($null -ne $btnLog) {
        $btnLog.TextMain = if ($script:LogClosed) { "显示日志" } else { "隐藏日志" }
        $btnLog.Invalidate()
    }
    Layout-All
}

function Set-LogCollapsed([bool]$collapsed) {
    $script:LogCollapsed = $collapsed
    Update-LogChrome
}

function Set-LogClosed([bool]$closed) {
    $script:LogClosed = $closed
    if (-not $closed) { $script:LogCollapsed = $false }
    Update-LogChrome
}

function ConvertTo-ReadableLog([string]$text) {
    if ([string]::IsNullOrEmpty($text)) { return '' }
    $lines = $text -split "`r?`n" | Where-Object { $_ -notmatch '##P##\s*\d+\s*/\s*\d+' }
    return ($lines -join "`r`n").TrimEnd()
}

function Set-LogVerbose([bool]$verbose) {
    $script:LogVerbose = $verbose
    try { Save-UiStyle } catch { }
    Update-LogChrome
    if ($verbose) {
        $log.Clear()
        if ($script:logFile -and (Test-Path -LiteralPath $script:logFile)) {
            $old = ConvertTo-ReadableLog ([IO.File]::ReadAllText($script:logFile, [Text.Encoding]::UTF8))
            if ($old) { Append-Log $old }
        }
        else {
            Append-Log "已切换到详细模式。"
        }
    }
    else {
        $log.Clear()
        if ($script:running -and $script:curTask) {
            Append-Log ("正在执行：{0}…" -f $script:curTask.Name)
        }
        else {
            Append-Log "简洁模式：运行任务时只显示开始、完成和结果。"
        }
    }
}

$btnLogDetail.Add_Click({ Set-LogVerbose (-not $script:LogVerbose) })
$btnLogFold.Add_Click({ Set-LogCollapsed (-not $script:LogCollapsed) })
$btnLogClose.Add_Click({ Set-LogClosed $true })
$btnLog.Add_Click({ Set-LogClosed (-not $script:LogClosed) })
$log.add_TextChanged({ try { Update-LogWatermark } catch { } })
Update-LogChrome

# ---------------- 启动初始化：整段在「窗口露脸之前」跑完 ----------------
# 原来这些活儿挂在 add_Shown 上，而 add_Shown 发生在窗口已经可见之后：
#   窗口先以「还没排版、控件还没上色」的样子露脸（黑块、空卡），
#   紧接着 Chrome 的 SWP_FRAMECHANGED + 第二次 Layout-All 又把整窗作废重绘一遍，
#   用户看到的那段「启动 / 加载 / 过渡画面」就是这么来的。
# 现在拆成独立函数：窗口还不可见时先做完排版和数据刷新，最后一次性露脸。
$script:uiLaidOut = $false
$script:uiLogReady = $false
function Initialize-StartupUi {
    if (-not $script:chrome) {
        $script:chrome = New-Object Scarlet.Chrome $form
        # 拖边缘缩放期间停掉 40ms 的立绘动画（动画每帧都要高质量缩放整张图，叠加重排会明显卡）；
        # 松手后立刻停掉节流、整窗重排一次，再恢复动画
        $script:chrome.ResizeStartCallback = [Action]{
            try { $script:layoutPending = $false; $script:layoutTimer.Stop() } catch { }
            try { $anim.Stop() } catch { }
        }
        $script:chrome.ResizeEndCallback = [Action]{
            try { $script:layoutPending = $false; $script:layoutTimer.Stop() } catch { }
            Layout-All
            try { $anim.Start() } catch { }
        }
        $form.ClientSize = New-Object System.Drawing.Size((S 1240), (S 824))
        Layout-All
        $script:uiLaidOut = $true
        try { Update-LibCard } catch { }
    }
    try { [Scarlet.Native]::DarkTitle($form.Handle) } catch { }
    # 启动时别让根目录输入框带着全选高亮出现
    try { $txtRoot.SelectionLength = 0; $txtRoot.SelectionStart = $txtRoot.TextLength } catch { }
    # 日志首行：窗口露脸之前就写好，免得可见之后才凭空冒出一行字
    if (-not $script:uiLogReady) {
        $script:uiLogReady = $true
        $rootReady = -not [string]::IsNullOrWhiteSpace($txtRoot.Text) -and (Test-Path -LiteralPath $txtRoot.Text)
        if ($script:tasks.Count -eq 0) {
            Append-Log "未找到可用任务，请检查「任务」文件夹。"
        }
        elseif ($rootReady) {
            Append-Log "就绪。当前游戏目录已选择，可以直接点击上方任务卡。"
        }
        else {
            Append-Log "就绪。请先选择游戏根目录，再点击上方任务卡。"
        }
    }
}

# 窗口已经可见后的兜底：正常启动路径下这里已经是空操作
$form.add_Shown({ Initialize-StartupUi })

# 从游戏列表查完补丁切回来，统计要跟着变
$form.add_Activated({ try { Update-LibCard } catch { } })


$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 400

# ---------------- 立绘待机呼吸 ----------------
# 单帧立绘 + 程序内变换：呼吸 3.4 秒周期（2.4px）、随机小跳、悬停放大 3.5%
$script:animT0 = [DateTime]::Now
$script:nextHop = [DateTime]::Now.AddSeconds((Get-Random -Minimum 8 -Maximum 15))
$script:hopAt = $null
$script:nextBlink = [DateTime]::Now.AddSeconds((Get-Random -Minimum 3 -Maximum 7))
$script:blinkUntil = [DateTime]::Now
$script:zoomCur = 1.0
$script:zoomTo = 1.0
$script:zoomHover = $false
$script:pokeUntil = [DateTime]::MinValue      # 被戳后的"兴奋期"，晶翼摆幅和跳幅都放大
$script:pokeZoomUntil = [DateTime]::MinValue
$script:hopPower = 7.0                        # 当前这一跳的起始高度（随机小跳 7，被戳 13）
$script:wingAmp = 1.0
$script:brEnv = 0.0                           # 呼吸包络：进出扇动时平滑，避免角度跳变
$script:brHold = $false                       # 标记：呼吸幅度正在收，收干净后翼从 0° 重新起扇
$script:flapUntil = [DateTime]::MinValue      # 晶翼"往背后扇"窗口：到点后掠扇动（待机每 10 秒一次）
$script:nextFlap = [DateTime]::Now.AddSeconds(10)   # 待机固定每 10 秒往背后扇一下
$script:surpriseUntil = [DateTime]::MinValue  # 点击"吓一跳"窗口：短促上下扇，不后掠
$script:surpriseMs = 430.0                    # 单次扇时长（ms）
$script:surpriseAmp = 12                      # 扇到第几档（12=满幅 8°，5≈3.3° 小幅）
$script:pokeLastAt = [DateTime]::MinValue      # 上一次点击时刻（判 3 秒连击窗口）
$script:pokeCombo = 0                          # 3 秒窗口内连击计数（1 大扇 / 2 小扇 / 3 跳+后扇）
$script:hopSeq = 0                             # 连续跳跃次数（第 3 次换成高跳缓落）
$script:hopLastAt = [DateTime]::MinValue
$script:hopRise = 380.0                        # 上升段时长（ms）
$script:hopFall = 0.0                          # 缓落段时长（ms，0=直接落地压缩）
$script:hopPending = $false                    # 跳跃中又被点到：落地静置后补跳，不吞掉
$script:hopNextAt = [DateTime]::MinValue       # 排队的跳最早可以在什么时候起跳（落地后留静置）
$script:hopRest = 420.0                        # 本次跳落地后要静置多久才允许下一次
$script:flapFrom = [DateTime]::MinValue        # 后掠扇动最早从什么时候开始（高跳要等升到顶点）
$script:tapAt = [DateTime]::MinValue          # 轻点（不到三下时的微小反应）
$anim = New-Object System.Windows.Forms.Timer
$anim.Interval = 40
$anim.Add_Tick({
    if ($null -eq $chibi -or $null -eq $chibi.Art) { return }
    $now = [DateTime]::Now
    $t = ($now - $script:animT0).TotalSeconds
    $k = 0.5 - 0.5 * [Math]::Cos(2 * [Math]::PI / 2.6 * $t)   # 呼吸 0..1..0（2.6 秒一轮，身体与翼同相）

    # 排队的跳跃：落地后要静置 240ms 才接（否则上一跳的落地压缩未收完就起跳，看着像连跳两下）
    if (($null -eq $script:hopAt) -and $script:hopPending -and ($now -ge $script:hopNextAt)) {
        $script:hopPending = $false
        $hgap2 = ($now - $script:hopLastAt).TotalSeconds
        if ($hgap2 -gt 8.0) { $script:hopSeq = 0 }
        $script:hopLastAt = $now
        $script:hopSeq++
        if ($script:hopSeq -ge 3) {
            # 第三次：拉到顶（64px，控件内能到的最上限），升到顶点后翅膀向后扑腾两下再缓落
            $script:hopPower = 64.0
            $script:hopRise = 520.0
            $script:hopFall = 1100.0
            $script:hopRest = 1200.0                          # 高跳落地后按 1.2 秒，不许紧跟小跳
            $script:flapFrom = $now.AddMilliseconds(520)      # 顶点开始扑腾
            $script:flapUntil = $now.AddMilliseconds(1680)    # 两轮 0.58s = 1.16s，落到地前收住
            $script:surpriseUntil = [DateTime]::MinValue
            $script:hopSeq = 0
        }
        elseif ($script:hopSeq -eq 2) {
            # 第二次：夹在中间（22px），单摆即可，不缓落
            $script:hopPower = 22.0
            $script:hopRise = 400.0
            $script:hopFall = 0.0
            $script:hopRest = 420.0
            $script:flapFrom = [DateTime]::MinValue
            $script:flapUntil = $now.AddMilliseconds(920)
            $script:surpriseUntil = [DateTime]::MinValue
        }
        else {
            # 第一次：13px 起手
            $script:hopPower = 13.0
            $script:hopRise = 380.0
            $script:hopFall = 0.0
            $script:hopRest = 420.0
            $script:flapFrom = [DateTime]::MinValue
            $script:flapUntil = $now.AddMilliseconds(900)
            $script:surpriseUntil = [DateTime]::MinValue
        }
        $script:hopAt = $now
    }

    # 随机小跳：0.55 秒抛物线，落地时压一下；正在跳（含高跳缓落）时不许插进来覆盖
    if (($null -eq $script:hopAt) -and ($now -ge $script:nextHop)) {
        $script:hopAt = $now
        $script:hopPower = 7.0
        $script:nextHop = $now.AddSeconds((Get-Random -Minimum 7 -Maximum 14))
    }
    $hopOff = 0.0; $landSq = 0.0
    if ($script:hopAt) {
        $ms = ($now - $script:hopAt).TotalMilliseconds
        $rise = $script:hopRise
        $fall = $script:hopFall
        if ($ms -lt $rise) {
            if ($fall -gt 0) {
                # 带缓落的跳：上升用 1/4 正弦，rise 结束正好停在最高点，与缓落段接得上
                $hopOff = -$script:hopPower * [Math]::Sin([Math]::PI * 0.5 * $ms / $rise)
            } else {
                # 普通跳：整条半波在 rise 内完成升起+落回，末值 0，随后进入落地压缩
                $hopOff = -$script:hopPower * [Math]::Sin([Math]::PI * $ms / $rise)
            }
        } elseif (($fall -gt 0) -and ($ms -lt ($rise + $fall))) {
            # 缓落：从顶点用 (1-u)^2 落下，起手慢、贴地快，看着是"飘下来"而不是自由落体
            $u = ($ms - $rise) / $fall
            $hopOff = -$script:hopPower * [Math]::Pow(1.0 - $u, 2.0)
        } elseif ($ms -lt ($rise + $fall + 220)) {
            # 落地压缩按高度分级，越高压得越深
            $sq = 2.6
            if ($script:hopPower -gt 30) { $sq = 5.0 }
            elseif ($script:hopPower -gt 18) { $sq = 4.2 }
            elseif ($script:hopPower -gt 10) { $sq = 3.4 }
            $landSq = $sq * [Math]::Sin([Math]::PI * ($ms - $rise - $fall) / 220)
        } else {
            $script:hopAt = $null
            $script:hopRise = 380.0
            $script:hopFall = 0.0
            $script:hopNextAt = $now.AddMilliseconds($script:hopRest)   # 落地静置：按这一次的档位给时长
        }
    }

    # 轻点（没凑满三下）：只往下压一下，不跳
    $tapSq = 0.0
    if ($script:tapAt -ne [DateTime]::MinValue) {
        $msT = ($now - $script:tapAt).TotalMilliseconds
        if ($msT -lt 150) { $tapSq = 2.2 * [Math]::Sin([Math]::PI * $msT / 150) }
        else { $script:tapAt = [DateTime]::MinValue }
    }

    # 悬停缩放：只看鼠标在不在立绘上——在就恒定 1.035，移开就回 1.0。
    # 不再按时长做尖峰回落（回落正好撞在跳跃顶点，看着像被拽回去/缩小）
    if ($script:zoomHover) { $script:zoomTo = 1.035 } else { $script:zoomTo = 1.0 }
    $script:zoomCur += ($script:zoomTo - $script:zoomCur) * 0.18

    # 眨眼：每 3–7 秒一次，持续 130ms（只换闭眼帧，身体不动）
    if ($now -ge $script:nextBlink) {
        $script:blinkUntil = $now.AddMilliseconds(130)
        $script:nextBlink = $now.AddSeconds((Get-Random -Minimum 3 -Maximum 7))
    }
    $chibi.Blink = ($now -lt $script:blinkUntil)

    # 幅度按"屏幕像素"给：翼 2° 在 428 图幅上约 1.7px 位移，身体必须同量级才看得出同步。
    # Squash 压顶部、Bob 抬整身，两者反向抵消；早期 3.4/2.8 净位移只剩 1px，看着像身体没动。
    # 现在压 2.4、抬 4.6 → 质心起伏约 3.5px，胸腔式呼吸，和翼同相（同一个 $k）
    $chibi.Squash = [float](2.4 * $k + $landSq + $tapSq)
    $chibi.Bob = [float](-4.6 * $k + $hopOff)
    $chibi.Zoom = [float]$script:zoomCur

    # 左键连击临时表情到期：回到触发前右键选定的表情。
    if ($script:tempFaceActive -and $now -ge $script:tempFaceUntil) {
        $script:tempFaceActive = $false
        $returnIdx = [int]$script:tempFaceReturnIdx
        if ($null -ne $chibi.BodyFaces -and $returnIdx -ge 0 -and $returnIdx -lt $chibi.BodyFaces.Length -and [int]$chibi.FaceIdx -ne $returnIdx) {
            $chibi.FaceFrom = [int]$chibi.FaceIdx
            $chibi.FaceIdx = $returnIdx
            $chibi.FaceMix = 0.0
        }
    }

    # 表情层交叉淡化：每 tick 推进 0.36，约 3 tick（0.12 秒）走完；走完把起点归位
    if ($chibi.FaceMix -lt 1.0) {
        $chibi.FaceMix = [float][Math]::Min(1.0, $chibi.FaceMix + 0.36)
        if ($chibi.FaceMix -ge 1.0) { $chibi.FaceFrom = $chibi.FaceIdx }
    }

    # 晶翼三套动作各管一件事，绝不叠加：
    #   跳跃       → 透视后收帧（翼展收窄、向背后扇；高跳扑腾两下）
    #   点击       → 主帧（绕枝根上下扫）
    #   每 10 秒    → 透视后收帧，收一下再展开
    #   其余       → 呼吸帧（0..16，极小幅）
    if ($now -ge $script:nextFlap) {
        $script:flapUntil = $now.AddMilliseconds(1150)
        $script:nextFlap = $now.AddSeconds(10)
    }
    $chibi.WingT = [float]$t
    $chibi.WingAmp = [float]1.0          # 走帧路径时不启用 back 后掠，避免两套形变叠在一起

    if ($null -ne $script:hopAt) {
        # 跳跃：整段行程跑一个 abs(sin)，升到顶点时收到最窄、落回来时展开
        # 行程够长（高跳）就跑两轮，正好是"扑腾两下"
        $msH = ($now - $script:hopAt).TotalMilliseconds
        $totH = $script:hopRise + $script:hopFall + 220.0
        $uH = [Math]::Min(1.0, [Math]::Max(0.0, $msH / $totH))
        $cyc = $(if ($totH -gt 900.0) { 2.0 } else { 1.0 })
        # 第三跳（最高那跳）用大幅度后收帧：翼展收到 76%，扑腾看得更开
        Set-WingSweepState $true ($script:hopPower -gt 30.0)
        $chibi.WingUseBreath = $false
        $chibi.WingFrameIdx = [int][Math]::Round([Math]::Abs([Math]::Sin([Math]::PI * $cyc * $uH)) * 12)
        $script:brEnv = 0.0
        $script:brHold = $false
    }
    elseif ($now -lt $script:surpriseUntil) {
        # 惊吓扇：走主帧 0→12→0，翼绕枝根整片上下扫
        $up = 1.0 - ($script:surpriseUntil - $now).TotalMilliseconds / $script:surpriseMs
        $up = [Math]::Min(1.0, [Math]::Max(0.0, $up))
        Set-WingSweepState $false $false
        $chibi.WingUseBreath = $false
        $chibi.WingFrameIdx = [int][Math]::Round([Math]::Sin([Math]::PI * $up) * $script:surpriseAmp)
        $script:brEnv = 0.0
        $script:brHold = $false
    }
    elseif ($now -lt $script:flapUntil) {
        # 待机 10 秒：往背后收一下再展开（1.15 秒走完）
        $u2 = 1.0 - ($script:flapUntil - $now).TotalMilliseconds / 1150.0
        $u2 = [Math]::Min(1.0, [Math]::Max(0.0, $u2))
        Set-WingSweepState $true $false
        $chibi.WingUseBreath = $false
        $chibi.WingFrameIdx = [int][Math]::Round([Math]::Abs([Math]::Sin([Math]::PI * $u2)) * 12)
        $script:brEnv = 0.0
        $script:brHold = $false
    }
    else {
        $script:brEnv = [Math]::Min(1.0, $script:brEnv + 0.08)
        $script:brHold = $false
        Set-WingSweepState $false $false
        $chibi.WingUseBreath = $true
        $chibi.WingFrameIdx = [int][Math]::Round($k * 16 * $script:brEnv)
    }
})
# 右键：循环切换表情（左键留给戳/连击/跳跃）
$chibi.Add_MouseDown({
    param($s, $e)
    $script:lastBtn = $e.Button
    if ($e.Button -ne [System.Windows.Forms.MouseButtons]::Right) { return }
    if ($null -eq $chibi.BodyFaces -or $chibi.BodyFaces.Length -lt 2) { return }
    $script:faceSlot = ($script:faceSlot + 1) % $chibi.BodyFaces.Length
    Set-Face $script:faceSlot
})

# 鼠标停在立绘上时轻轻放大一点，表示"注意到你了"
$chibi.Add_MouseEnter({ $script:zoomHover = $true })
$chibi.Add_MouseLeave({ $script:zoomHover = $false })

# ---------------- 点击交互 ----------------
# 戳一下：立刻跳一下（复用随机小跳的抛物线）+ 随机台词（金色气泡 2.6 秒）
$chibi.Cursor = [System.Windows.Forms.Cursors]::Hand
$script:pokeCount = 0
$script:pokeIdle = @(
    '别戳了，会坏的。'
    '……你手很闲吗？'
    '再戳一下试试。'
    '晶翼今天不亮，省着点用。'
    '看什么看，没见过会炸的？'
    '嗯…这回就饶了你。'
    '（小声）才、才不是给你跳的。'
    '四代目上线，别乱摸。'
    '一本正经在待机呢。'
    '戳一下不够，还想戳几下？'
)
$script:pokeBusy = @(
    '手别乱动，正跑着呢。'
    '现在戳我，活儿会出错的。'
    '等跑完再陪你玩。'
)
$script:pokeRare = @(
    '……第十下。你赢了，我记着了。'
    '再戳下去，我就把复盘的图全给你烧了。'
)
$chibi.Add_Click({
    # 右键用于切表情，不参与戳/连击（Click 事件对右键也会触发，必须在这里拦掉）
    if ($script:lastBtn -eq [System.Windows.Forms.MouseButtons]::Right) { return }
    $script:pokeCount++
    $now2 = [DateTime]::Now

    # 3 秒连击窗口：断档就重新计
    $gap = ($now2 - $script:pokeLastAt).TotalSeconds
    if ($gap -gt 3.0) { $script:pokeCombo = 0 }
    $script:pokeLastAt = $now2
    $script:pokeCombo++
    $hit = $script:pokeCombo

    # 跳跃/缓落进行中：点击不打断——不改位移、不改翼的动作；该跳的那一下排队，落地接着跳
    $jumping = ($null -ne $script:hopAt)
    if ($jumping) {
        if (($hit % 3) -eq 0) { $script:hopPending = $true }
    }
    else {
        $phase = (($hit - 1) % 3) + 1
        if ($phase -eq 1) {
            # 第 1 下：惊吓，大幅上下扇。
            $script:surpriseAmp = 12
            $script:surpriseMs = 430.0
            $script:surpriseUntil = $now2.AddMilliseconds($script:surpriseMs)
            $script:tapAt = $now2
            Set-ClickFace '05_surprise' 0.9
        }
        elseif ($phase -eq 2) {
            # 第 2 下：害羞，小幅应激扇动。
            $script:surpriseAmp = 5
            $script:surpriseMs = 300.0
            $script:surpriseUntil = $now2.AddMilliseconds($script:surpriseMs)
            $script:tapAt = $now2
            Set-ClickFace '03_shy' 1.2
        }
        else {
            # 第 3 下：愤怒 + 跳跃后扇（真正的起跳交给 tick 的排队逻辑，保证不被吞）。
            $script:hopPending = $true
            $script:surpriseUntil = [DateTime]::MinValue
            Set-ClickFace '02_angry' 2.4
        }
    }
    $script:nextHop = $now2.AddSeconds((Get-Random -Minimum 8 -Maximum 15))
    $line = $null
    if ($chibi.Running) {
        $line = $script:pokeBusy | Get-Random
    }
    elseif (($script:pokeCount % 10) -eq 0) {
        $line = $script:pokeRare | Get-Random
    }
    else {
        $line = $script:pokeIdle | Get-Random
    }
    $chibi.BadgeKind = 4
    $chibi.Badge = $line
    $chibi.BadgeUntil = [DateTime]::Now.AddSeconds(2.6)
    $script:badgeEndAt = $chibi.BadgeUntil
    $script:badgeTimer.Stop()
    $script:badgeTimer.Start()
    $chibi.Invalidate()
})

# ---------------- 帮助函数 ----------------
function Append-Log([string]$text) {
    if ($null -eq $text) { return }
    $log.AppendText($text + "`r`n")
    $log.SelectionStart = $log.TextLength
    $log.ScrollToCaret()
}

function Set-Running([bool]$on, [string]$stateText, [int]$kind = 0, [int]$hold = 0) {
    $script:running = $on
    try {
        if ($on) { Update-LogStatus 'run' }
        elseif ($kind -eq 1) { Update-LogStatus 'ok' }
        elseif ($kind -eq 2) { Update-LogStatus 'err' }
        elseif ($kind -eq 3) { Update-LogStatus 'stop' }
        else { Update-LogStatus 'idle' }
    } catch { }
    # 运行态不压暗按钮：全部保持可点，只把"正在跑的那一块"提亮 + 底部亮条
    foreach ($k in $script:btnMap.Keys) {
        $b = $script:btnMap[$k]
        $b.Enabled = $true
        $b.Active = $on -and $script:curTask -and ($k -eq $script:curTask.Id)
        $b.Invalidate()
    }
    if ($Shot -and $ShotRunning -and -not $script:curTask -and $script:tasks.Count -gt 0) {
        $script:btnMap[$script:tasks[0].Id].Active = $on
        $script:btnMap[$script:tasks[0].Id].Invalidate()
    }
    $btnBrowse.Enabled = $true
    $btnGames.Enabled = $true
    $btnClean.Enabled = $true
    $txtRoot.ReadOnly = $on
    $btnStop.Enabled = $on
    $btnStop.Face = if ($on) { $C_CRIMSON } else { $C_LINE }
    $btnStop.Ink = if ($on) { [System.Drawing.Color]::White } else { $C_GREY }
    $btnStop.Invalidate()
    $chibi.Running = $on
    # 气泡：运行中固定"运行中"；结束后按 kind 配色并保留 hold 秒
    if ($on) {
        $chibi.Badge = "运行中"
        $chibi.BadgeKind = 0
        $chibi.BadgeUntil = [DateTime]::MaxValue
        $script:badgeTimer.Stop()
    }
    else {
        $chibi.BadgeKind = $kind
        # 表情：完成→音符，异常→汗滴（与气泡同时出现，气泡走，表情也走）
        if ($kind -eq 1) { Set-Expression '音符' ($hold + 0.4) }
        elseif ($kind -eq 2) { Set-Expression '汗滴' ($hold + 0.4) }
        if ($hold -gt 0 -and $stateText) {
            $chibi.Badge = $stateText
            $chibi.BadgeUntil = (Get-Date).AddSeconds($hold)
            $script:badgeEndAt = $chibi.BadgeUntil
            $script:badgeTimer.Start()
        }
        else {
            $chibi.Badge = ""
            $chibi.BadgeUntil = [DateTime]::MinValue
        }
    }
    $chibi.Invalidate()
    $bar.Visible = $on
    $bar.Indeterminate = $on
    if ($on) {
        $script:startTime = Get-Date
    } else {
        $bar.Indeterminate = $false
        $bar.Value = 0
        $script:pulse = 0
        $chibi.Pulse = 0
    }
    try { Layout-All } catch { }
    if ($stateText) { $lblState.Text = $stateText }
    # 台词随状态变（galgame 台词条）
    if ($on) { $script:quoteText = "别弄坏我的宝贝哦。" }
    elseif ($kind -eq 1) { $script:quoteText = "哼，还算像样。" }
    elseif ($kind -eq 2) { $script:quoteText = "喂——这里不对吧？" }
    $side.Invalidate()
}

function Get-LatestTaskOutput {
    param([datetime]$Since = [datetime]::MinValue)

    # 只把任务常见的数据/报告文件当作“结果”；截图、诊断日志、界面配置和内部缓存不参与。
    $resultExt = @('.csv', '.xlsx', '.xls', '.json', '.txt', '.html', '.htm', '.xml')
    $excludeNames = @('界面配置.json', '诊断日志.txt', '未处理异常.txt', '游戏状态.json')

    $items = @(Get-ChildItem -LiteralPath $OutDir -File -ErrorAction SilentlyContinue | Where-Object {
        $_.LastWriteTime -ge $Since -and
        ($resultExt -contains $_.Extension.ToLowerInvariant()) -and
        ($excludeNames -notcontains $_.Name) -and
        ($_.Name -notlike '_*') -and
        ($_.BaseName -notmatch '诊断|异常|错误|调试|日志')
    })

    $ranked = foreach ($f in $items) {
        $score = 0
        if ($f.BaseName -match '_\d{8}(-\d{4,6})?$') { $score += 100 }
        if ($f.BaseName -like '*_最新') { $score += 110 }
        if ($f.Extension.ToLowerInvariant() -in @('.csv', '.xlsx', '.xls')) { $score += 20 }
        [pscustomobject]@{ File = $f; Score = $score; Time = $f.LastWriteTime }
    }

    @($ranked | Sort-Object @{Expression='Score';Descending=$true}, @{Expression='Time';Descending=$true} |
        ForEach-Object { $_.File })
}

function Start-Task([object]$task, [switch]$KeepLog) {
    if ($script:running) { return }
    # 用户主动启动任务时自动展开日志，避免面板被收起/关闭后误以为按钮没响应。
    try {
        if ($script:LogClosed -or $script:LogCollapsed) { Set-LogClosed $false }
    } catch { }
    $script:curTask = $task

    if ($task.NeedsRoot) {
        $r = $txtRoot.Text.Trim()
        if (-not $r -or -not (Test-Path -LiteralPath $r)) {
            Show-AppMessageBox("游戏根目录无效：$r", "错误") | Out-Null
            return
        }
    }

    if ($task.NeedsConfirm) {
        $ans = Show-AppMessageBox($task.ConfirmText, "确认", "YesNo", "Question")
        if ($ans -ne "Yes") { return }
    }

    # 组装要执行的脚本与参数
    $targetScript = ''
    $quotedArgs = ''
    if ($task.Inline) {
        $targetScript = Join-Path $RootDir "核心\执行任务.ps1"
        $quotedArgs = "-TaskId '" + $task.Id + "'"
        if ($task.NeedsRoot) { $quotedArgs += " -Root '" + $txtRoot.Text.Trim() + "'" }
        $quotedArgs += " -Out '" + $OutDir + "'"
    }
    else {
        $targetScript = Join-Path $RootDir $task.Script
        $parts = @()
        foreach ($a in $task.Args) { $parts += ($a -replace '\{Root\}', $txtRoot.Text.Trim()) }
        $quotedArgs = ($parts | ForEach-Object { if ($_ -match '\s') { "'$_'" } else { $_ } }) -join ' '
    }

    if (-not (Test-Path -LiteralPath $targetScript)) {
        Show-AppMessageBox("找不到脚本：$targetScript", "错误") | Out-Null
        return
    }

    if ($KeepLog -and $script:logFile -and (Test-Path -LiteralPath $script:logFile)) {
        $script:readPos = (Get-Item -LiteralPath $script:logFile).Length
        if ($script:LogVerbose) {
            Append-Log ""
            Append-Log ("=== {0}   {1} ===" -f $task.Name, (Get-Date -Format "HH:mm:ss"))
        }
        else {
            Append-Log ""
            Append-Log ("正在继续：{0}…" -f $task.Name)
        }
    }
    else {
        $script:logFile = Join-Path $env:TEMP ("guilog_" + [guid]::NewGuid().ToString("N") + ".txt")
        $script:readPos = 0
        $log.Clear()
        if ($script:LogVerbose) {
            Append-Log ("=== {0}   {1} ===" -f $task.Name, (Get-Date -Format "HH:mm:ss"))
            Append-Log ("脚本：$targetScript $quotedArgs")
        }
        else {
            Append-Log ("正在执行：{0}…" -f $task.Name)
        }
    }

    $inner = "& '" + $targetScript + "' " + $quotedArgs + `
             " *>&1 | ForEach-Object { Add-Content -LiteralPath '" + $script:logFile + "' -Value `$_ -Encoding UTF8 }"
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = "powershell.exe"
    $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -Command "' + $inner + '"'
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $RootDir
    $script:proc = [System.Diagnostics.Process]::Start($psi)

    Set-Running $true ("{0} 运行中…" -f $task.Name)
    $timer.Start()
}

function Refresh-Log() {
    if (-not $script:logFile) { return }
    if (-not (Test-Path -LiteralPath $script:logFile)) { return }
    try {
        $fs = New-Object System.IO.FileStream($script:logFile, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        $fs.Position = $script:readPos
        $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8)
        $chunk = $sr.ReadToEnd()
        $script:readPos = $fs.Position
        $sr.Close(); $fs.Close()
        if ($chunk -and $chunk.Length -gt 0) {
            $visibleLines = New-Object System.Collections.Generic.List[string]
            foreach ($line in ($chunk -split "`r?`n")) {
                if ($line -match '##P##\s*(\d+)\s*/\s*(\d+)') {
                    $n = [int]$Matches[1]; $tot = [int]$Matches[2]
                    if ($tot -gt 0) {
                        $bar.Indeterminate = $false
                        $bar.Maximum = $tot
                        if ($n -ge 0 -and $n -le $tot) { $bar.Value = $n }
                    }
                    continue
                }
                if ($script:LogVerbose) { $visibleLines.Add($line) }
            }
            if ($script:LogVerbose -and $visibleLines.Count -gt 0) {
                Append-Log (($visibleLines -join "`r`n").TrimEnd())
            }
        }
    } catch { }
}

function Finish-Task() {
    Refresh-Log
    $timer.Stop()
    $fu = $null
    if ($script:proc -and $script:proc.HasExited) {
        $code = $script:proc.ExitCode
        $sec = [math]::Round(((Get-Date) - $script:startTime).TotalSeconds, 1)
        $ok = ($code -eq 0)
        if ($script:LogVerbose) {
            Append-Log ("=== 结束：退出码 {0}，耗时 {1}s ===" -f $code, $sec)
        }
        elseif ($ok) {
            Append-Log ("已完成：{0}（耗时 {1} 秒）。" -f $script:curTask.Name, $sec)
        }
        else {
            Append-Log ("任务未完成（退出码 {0}）。可切换到「详细模式」查看原因。" -f $code)
        }
        if ($ok) {
            $lblState.ForeColor = $C_GOLD
            Set-Running $false ("完成（{0}s）" -f $sec) 1 6
            try {
                $newest = Get-LatestTaskOutput -Since $script:startTime | Select-Object -First 1
                if ($newest) {
                    if ($script:LogVerbose) {
                        Append-Log ("本次产物：{0}（点「最新结果」可直接打开）" -f $newest.FullName)
                    }
                    else {
                        Append-Log "产物已生成，可点上方「最新结果」打开。"
                    }
                }
            } catch { }
            if ($script:curTask -and $script:curTask.FollowUp) { $fu = $script:curTask.FollowUp }
        }
        else {
            $lblState.ForeColor = [System.Drawing.Color]::FromArgb(230, 140, 120)
            Set-Running $false ("异常结束，退出码 {0}" -f $code) 2 6
        }
    }
    else {
        Set-Running $false "已停止" 3 4
        Append-Log $(if ($script:LogVerbose) { "== 任务已停止 ==" } else { "任务已停止。" })
    }
    $script:proc = $null
    $script:curTask = $null

    if ($fu) {
        $ans = Show-AppMessageBox($fu.ConfirmText, "下一步", "YesNo", "Question")
        if ($ans -eq "Yes") {
            $next = [pscustomobject]@{
                Id = 'FollowUp'; Name = $fu.Name; NeedsRoot = $false; NeedsConfirm = $false
                ConfirmText = ''; Inline = $false; Script = $fu.Script; Args = @($fu.Args)
            }
            Start-Task -task $next -KeepLog
        }
        else { Append-Log $(if ($script:LogVerbose) { "== 已选择不实跑，流程到此为止 ==" } else { "已取消后续步骤。" }) }
    }
}

# ---------------- 事件 ----------------
$timer.add_Tick({
    Refresh-Log
    if ($script:proc -and $script:proc.HasExited) { Finish-Task }
    elseif ($script:running -and $script:startTime) {
        $lblState.Text = ("运行中 {0}s" -f [math]::Round(((Get-Date) - $script:startTime).TotalSeconds))
        $script:pulse = ($script:pulse + 1) % 20
        $chibi.Pulse = $script:pulse
    }
})

$btnBrowse.add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "选择游戏根目录"
    if ($txtRoot.Text -and (Test-Path -LiteralPath $txtRoot.Text)) { $dlg.SelectedPath = $txtRoot.Text }
    if ($dlg.ShowDialog() -eq "OK") { $txtRoot.Text = $dlg.SelectedPath; Save-Config }
})

$btnOpenOut.add_Click({ Start-Process explorer.exe $OutDir })

$btnReport.add_Click({
    $f = Get-LatestTaskOutput | Select-Object -First 1
    if ($null -eq $f) {
        Show-AppMessageBox("还没找到任务结果文件。先运行一次任务，或点「打开输出」查看全部文件。", "暂无结果") | Out-Null
        return
    }
    if ($script:LogVerbose) {
        Append-Log ("打开最新结果：{0}（{1} {2}）" -f $f.Name, $f.LastWriteTime.ToString("MM-dd HH:mm"), ("{0:N0} KB" -f ($f.Length / 1KB)))
    }
    else {
        Append-Log "已打开最新结果。"
    }
    Start-Process $f.FullName
})

$btnClean.add_Click({
    if ($script:running) {
        Show-AppMessageBox("任务正在运行，输出目录里的文件还在写，等跑完再清理。", "提示") | Out-Null
        return
    }
    $keep = 20
    $groups = @{}
    foreach ($f in (Get-ChildItem -LiteralPath $OutDir -File)) {
        if ($f.Name -eq '界面配置.json') { continue }
        if ($f.Name -match '^(?<pre>[^_]+)_\d{8}-\d{4,6}') {
            $pre = $Matches['pre']
            if (-not $groups.ContainsKey($pre)) { $groups[$pre] = New-Object System.Collections.ArrayList }
            [void]$groups[$pre].Add($f)
        }
    }
    $victims = New-Object System.Collections.ArrayList
    foreach ($k in $groups.Keys) {
        $sorted = @($groups[$k] | Sort-Object LastWriteTime -Descending)
        if ($sorted.Count -gt $keep) {
            for ($i = $keep; $i -lt $sorted.Count; $i++) { [void]$victims.Add($sorted[$i]) }
        }
    }
    if ($victims.Count -eq 0) {
        Show-AppMessageBox("输出目录很干净：每类产物的数量都没超过 $keep 份。", "提示") | Out-Null
        return
    }
    $mb = [math]::Round((($victims | Measure-Object Length -Sum).Sum / 1MB), 2)
    $msg = "每类产物只保留最近 $keep 份，将删除旧文件 $($victims.Count) 个，共 $mb MB。`n`n删除后不可恢复（不走回收站）。确定吗？"
    if (Show-AppMessageBox($msg, "清理输出", "YesNo", "Warning") -ne "Yes") { return }
    $ok = 0
    foreach ($v in $victims) {
        try { Remove-Item -LiteralPath $v.FullName -Force; $ok++ } catch { Append-Log ("删除失败：{0} -> {1}" -f $v.Name, $_.Exception.Message) }
    }
    Append-Log ("清理输出：已删除 {0} 个旧文件，约 {1} MB" -f $ok, $mb)
})

# ---------------- 译文对照：引擎识别 / 原文抽取 / 译文读取 ----------------
# 只读，不改游戏任何文件；结果只在内存里用
function Add-OrigText($map, [string]$t) {
    if ($null -eq $t) { return }
    $t = $t -replace "`r", ''
    if ($t.Trim().Length -eq 0) { return }
    if ($map.Contains($t)) { $map[$t] = [int]$map[$t] + 1 } else { $map[$t] = 1 }
}

# 扫条目目录，找现成的译文交换文件（MTool / SLR / 其它汉化工具留下的），只读
function Find-TransFiles([string]$dir) {
    $res = @()
    if (-not $dir -or -not (Test-Path -LiteralPath $dir)) { return $res }
    foreach ($pat in @('ManualTransFile*.json', '*_translated.json', '*.trans')) {
        $hits = Get-ChildItem -LiteralPath $dir -Recurse -File -Filter $pat -Depth 2 -Force -ErrorAction SilentlyContinue
        foreach ($h in $hits) { $res += $h.FullName }
    }
    return (@($res | Select-Object -Unique))
}

# 抽样判定文本语言：日文原文假名多，汉化版几乎纯汉字
function Get-TextLanguage($orig) {
    $jp = 0; $zh = 0; $n = 0
    foreach ($k in $orig.Keys) {
        if ($n -ge 240) { break }
        $s = [string]$k
        if ($s.Trim().Length -lt 2) { continue }
        $n++
        if ($s -match '[\u3040-\u30FF]') { $jp++ }
        elseif ($s -match '[\u4E00-\u9FFF]') { $zh++ }
    }
    if ($n -eq 0) { return @{ Kind = '无文本'; Jp = 0; Zh = 0; N = 0 } }
    $jpR = [math]::Round($jp * 100.0 / $n, 0)
    $zhR = [math]::Round($zh * 100.0 / $n, 0)
    $kind = '混杂'
    if ($jpR -ge 35) { $kind = '日文原文' }
    elseif ($zhR -ge 60) { $kind = '已是中文' }
    return @{ Kind = $kind; Jp = $jp; Zh = $zh; N = $n; JpR = $jpR; ZhR = $zhR }
}

function Get-GameEngine([string]$dir) {
    if (-not $dir) { return '无路径' }
    if (-not (Test-Path -LiteralPath $dir)) { return '缺失' }
    if (Test-Path -LiteralPath (Join-Path $dir 'www\data\System.json')) { return 'MV' }
    if (Test-Path -LiteralPath (Join-Path $dir 'data\System.json')) { return 'MZ' }
    # Ren'Py：源码版根目录必有 renpy\ 或 game\script_version.txt；发布版 game\ 顶层有 .rpy/.rpa/.rpyc
    # 注意不能只查 game\ 顶层：源码版脚本常放在 game\scripts\ 子目录里
    $gd = Join-Path $dir 'game'
    if (Test-Path -LiteralPath $gd) {
        if ((Test-Path -LiteralPath (Join-Path $dir 'renpy')) -or (Test-Path -LiteralPath (Join-Path $gd 'script_version.txt'))) { return 'RenPy' }
        foreach ($ext in @('*.rpy', '*.rpa', '*.rpyc')) {
            $one = Get-ChildItem -LiteralPath $gd -Filter $ext -File -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($one) { return 'RenPy' }
        }
    }
    $wd = Join-Path $dir 'Data'
    if (Test-Path -LiteralPath $wd) {
        $dat = Get-ChildItem -LiteralPath $wd -Filter *.dat -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($dat) { return 'Wolf' }
    }
    # KiriKiri：根目录有 .xp3 归档（data.xp3 / patch.xp3 等）
    foreach ($ext in @('*.xp3', '*.XP3')) {
        $one = Get-ChildItem -LiteralPath $dir -Filter $ext -File -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($one) { return 'KiriKiri' }
    }
    return '其他'
}

function Get-GameDataDir([string]$dir, [string]$engine) {
    if ($engine -eq 'MV') { return (Join-Path $dir 'www\data') }
    if ($engine -eq 'MZ') { return (Join-Path $dir 'data') }
    return $null
}

# 抽 MV/MZ 的 data\*.json 里的可翻译文本（对话 401/405、选项 102、数据库 name/description）
function Get-GameTexts([string]$dataDir, [scriptblock]$onProgress) {
    $map = New-Object System.Collections.Specialized.OrderedDictionary
    if (-not (Test-Path -LiteralPath $dataDir)) { return $map }
    $files = @(Get-ChildItem -LiteralPath $dataDir -Filter 'Map*.json' -ErrorAction SilentlyContinue)
    foreach ($n in @('CommonEvents.json', 'Items.json', 'Weapons.json', 'Armors.json', 'Skills.json', 'States.json', 'Actors.json', 'Classes.json', 'Enemies.json', 'Troops.json')) {
        $p = Join-Path $dataDir $n
        # 不用 Get-Item：个别目录 Test-Path 通但 Get-Item 解析失败，会把错误刷满 stderr
        if (Test-Path -LiteralPath $p) { $files += [pscustomobject]@{ FullName = $p; Name = $n } }
    }
    $i = 0
    foreach ($f in $files) {
        $i++
        if ($onProgress -and ($i % 20 -eq 0)) { & $onProgress $i $files.Count }
        # 先粗筛：没有 401/405/102 的地图直接跳过，省掉绝大多数解析时间
        $raw = $null
        try { $raw = [System.IO.File]::ReadAllText($f.FullName) } catch { continue }
        if ($raw.Length -eq 0) { continue }
        if (($f.Name -match '^Map' -or $f.Name -eq 'CommonEvents.json') -and ($raw -notmatch '"code"\s*:\s*(401|405|102)\s*[,}]')) { continue }
        try { $o = $raw | ConvertFrom-Json } catch { continue }
        if ($f.Name -match '^Map' -or $f.Name -eq 'CommonEvents.json') {
            $evs = $o
            if ($null -ne $o.PSObject.Properties['data']) { $evs = $o.data }
            foreach ($ev in $evs) {
                if ($null -eq $ev) { continue }
                $lst = $ev.list
                if ($null -eq $lst) { continue }
                foreach ($cmd in $lst) {
                    if ($null -eq $cmd) { continue }
                    $code = 0
                    try { $code = [int]$cmd.code } catch { continue }
                    if ($code -eq 401 -or $code -eq 405) {
                        Add-OrigText $map ([string]$cmd.parameters[0])
                    } elseif ($code -eq 102) {
                        foreach ($t2 in $cmd.parameters[0]) { Add-OrigText $map ([string]$t2) }
                    }
                }
            }
        } else {
            foreach ($row in $o.data) {
                if ($null -eq $row) { continue }
                Add-OrigText $map ([string]$row.name)
                if ($null -ne $row.PSObject.Properties['description']) { Add-OrigText $map ([string]$row.description) }
            }
        }
    }
    return $map
}

# 读译文：{原文:译文} 对象，或 [{原文,译文}] 数组；字段名宽容
function Read-TransJson([string]$path) {
    $h = New-Object System.Collections.Specialized.OrderedDictionary
    if (-not (Test-Path -LiteralPath $path)) { return $h }
    try { $o = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $h }
    if ($o -is [System.Array]) {
        foreach ($e in $o) {
            $k = $null; $v = $null
            foreach ($pn in @('原文', 'source', 'src', 'original', 'key', 'Source', 'ori')) {
                if ($null -ne $e.PSObject.Properties[$pn]) { $k = [string]$e.$pn; break }
            }
            foreach ($pn in @('译文', 'target', 'dst', 'translation', 'value', 'Target', 'trans')) {
                if ($null -ne $e.PSObject.Properties[$pn]) { $v = [string]$e.$pn; break }
            }
            if ($k -and $k.Trim().Length -gt 0) { $h[$k] = $(if ($v) { $v } else { '' }) }
        }
    } else {
        foreach ($p in $o.PSObject.Properties) {
            if ($p.Name.Trim().Length -gt 0) { $h[$p.Name] = [string]$p.Value }
        }
    }
    return $h
}

# ==== 游戏状态：一行一个结论，落盘缓存，免得每次开列表都重抽一遍文本 ====
$script:StateFile  = Join-Path $OutDir '游戏状态.json'
$script:StateCache = $null
$script:StateTip   = '待翻译'

# 标题缓存：读一次 System.json / Game.ini 就记下来，别每次开列表都扫
$script:TitleFile  = Join-Path $OutDir '游戏标题.json'
$script:TitleCache = $null

function Get-TitleCache {
    if ($null -ne $script:TitleCache) { return $script:TitleCache }
    $h = @{}
    if (Test-Path -LiteralPath $script:TitleFile) {
        try {
            $o = Get-Content -LiteralPath $script:TitleFile -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($p in $o.PSObject.Properties) { $h[$p.Name] = $p.Value }
        } catch { }
    }
    $script:TitleCache = $h
    return $h
}

function Save-TitleCache {
    try {
        $c = Get-TitleCache
        $o = [ordered]@{}
        foreach ($k in ($c.Keys | Sort-Object)) { $o[$k] = $c[$k] }
        ($o | ConvertTo-Json -Depth 5) | Set-Content -LiteralPath $script:TitleFile -Encoding UTF8
    } catch { }
}

function Get-StateCache {
    if ($null -ne $script:StateCache) { return $script:StateCache }
    $h = @{}
    if (Test-Path -LiteralPath $script:StateFile) {
        try {
            $o = Get-Content -LiteralPath $script:StateFile -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($p in $o.PSObject.Properties) { $h[$p.Name] = $p.Value }
        } catch { }
    }
    $script:StateCache = $h
    return $h
}

function Save-StateCache {
    try {
        $c = Get-StateCache
        $o = [ordered]@{}
        foreach ($k in ($c.Keys | Sort-Object)) { $o[$k] = $c[$k] }
        ($o | ConvertTo-Json -Depth 5) | Set-Content -LiteralPath $script:StateFile -Encoding UTF8
    } catch { }
}

# 状态键：日文原文 / 已是中文 / 无文本 = 抽过文本的判定；其余是没抽到或文件不在
function Get-StateLabel([string]$k) {
    switch ($k) {
        '日文原文'   { return '待翻译' }
        '已是中文'   { return '已汉化' }
        '无文本'     { return '无文本' }
        'undetected' { return '未检测' }
        'nostruct'   { return '无结构' }
        'noexe'      { return '缺主程序' }
        'unmounted'  { return '目录不在' }
        default      { return '未知' }
    }
}

# 标题清洗：去掉网址和作者塞在标题里的广告、按键说明
function Clean-GameTitle([string]$t) {
    if (-not $t) { return '' }
    $t = $t.Trim()
    $cuts = @(' / ', '【', ' 免费分享', ' 此游戏免费分享', ' 操作建议', ' ~按键', ' 按键', '（操作', ' 建议使用', ' 推荐使用')
    foreach ($c in $cuts) {
        $i = $t.IndexOf($c)
        if ($i -gt 0) { $t = $t.Substring(0, $i) }
    }
    # 作者常把按键说明塞进标题：「亡国公主爱丽丝 1.00 Shift:快走 A:对话记录」
    $km = [regex]::Match($t, ' [A-Z][A-Za-z]*:')
    if ($km.Success -and $km.Index -gt 0) { $t = $t.Substring(0, $km.Index) }
    # 只在确实出现网址时才清域名：有些作者把品牌名写成 GORPG.CLUB 这种，不能一律当网址删掉
    if ($t -match '(?i)https?://|www\.') {
        $t = [regex]::Replace($t, '(?i)(https?://)?(www\.)?[A-Za-z0-9\.\-]+\.(com|net|gay|org|top|xyz|club|cn|jp)(/\S*)?', '')
    }
    $t = [regex]::Replace($t, '\s+', ' ').Trim()
    if ($t.Length -gt 48) { $t = $t.Substring(0, 48).Trim() }
    return $t
}

# Game.ini / RPG_RT.ini 的 Title=：日系多是 Shift-JIS(932)，汉化版多是 GBK(936)，
# 逐个解码给标题打分（汉字/假名/ASCII 算好，半角片假名乱码算坏），取最高分
function Read-IniTitle([string]$path) {
    try {
        $bytes = [System.IO.File]::ReadAllBytes($path)
    } catch { return '' }
    $cands = @()
    $utf8 = New-Object System.Text.UTF8Encoding($false, $true)
    try { $cands += $utf8.GetString($bytes) } catch { }
    foreach ($cp in @(936, 932)) {
        try { $cands += [System.Text.Encoding]::GetEncoding($cp).GetString($bytes) } catch { }
    }
    $best = ''; $bestScore = -999
    foreach ($c in $cands) {
        $m = [regex]::Match($c, '(?im)^\s*Title\s*=\s*(.+)$')
        if (-not $m.Success) { continue }
        $v = $m.Groups[1].Value.Trim()
        if (-not $v) { continue }
        $bad = ([regex]::Matches($v, '[\uFF61-\uFF9F\uFFFD]')).Count
        $good = ([regex]::Matches($v, '[\u4E00-\u9FFF\u3040-\u30FFA-Za-z0-9]')).Count
        $score = $good - (2 * $bad)
        if ($score -gt $bestScore) { $bestScore = $score; $best = $v }
    }
    return $best
}

# 找这个包自己的名字：System.json / package.json / Game.ini，读不到就返回空
function Get-GameTitle([string]$dir, [string]$eng) {
    $t = ''; $src = ''
    $dd = Get-GameDataDir $dir $eng
    if ($dd) {
        $sys = Join-Path $dd 'System.json'
        if (Test-Path -LiteralPath $sys) {
            try {
                $o = Get-Content -LiteralPath $sys -Raw -Encoding UTF8 | ConvertFrom-Json
                if ($null -ne $o.PSObject.Properties['gameTitle']) {
                    $v = [string]$o.gameTitle
                    if ($v -and $v.Trim()) { $t = $v; $src = 'System.json' }
                }
            } catch { }
        }
    }
    if (-not $t) {
        foreach ($p in @($dir, (Join-Path $dir 'www'))) {
            $pkg = Join-Path $p 'package.json'
            if (Test-Path -LiteralPath $pkg) {
                try {
                    $o2 = Get-Content -LiteralPath $pkg -Raw -Encoding UTF8 | ConvertFrom-Json
                    if ($null -ne $o2.PSObject.Properties['name']) {
                        $v2 = ([string]$o2.name).Trim()
                        # 模板默认名是 rmmz-game 这类，等于没有名字
                        $dummy = @('rmmz-game', 'rmmv-game', 'rpgmaker', 'game', 'untitled', 'rpg maker mv', 'rpg maker mz')
                        if ($v2 -and ($dummy -notcontains $v2.ToLower())) {
                            $t = $v2; $src = 'package.json'; break
                        }
                    }
                } catch { }
            }
        }
    }
    if (-not $t) {
        foreach ($ini in @('Game.ini', 'RPG_RT.ini')) {
            $ip = Join-Path $dir $ini
            if (Test-Path -LiteralPath $ip) {
                $v3 = Read-IniTitle $ip
                if ($v3) { $t = $v3; $src = $ini; break }
            }
        }
    }
    return @{ Title = (Clean-GameTitle $t); Src = $src }
}

# 状态归并成「看不看得懂」的四个桶：还要翻 / 已经中文 / 还没体检 / 抽不了
function Get-StateBucket([string]$k) {
    switch ($k) {
        '日文原文' { return '待翻译' }
        '已是中文' { return '已汉化' }
        'undetected' { return '未检测' }
        default { return '抽不了' }
    }
}

# 排前面的是“还该干活”的
function Get-StateRank([string]$k) {
    switch ($k) {
        '日文原文'   { return 0 }
        'undetected' { return 1 }
        'nostruct'   { return 2 }
        'noexe'      { return 3 }
        '已是中文'   { return 4 }
        '无文本'     { return 5 }
        'unmounted'  { return 6 }
        default      { return 7 }
    }
}

function Get-StateColor([string]$k) {
    switch ($k) {
        '日文原文'   { return $C_GOLD }
        '已是中文'   { return [System.Drawing.Color]::FromArgb(150, 190, 196) }
        'undetected' { return $C_GREY }
        'nostruct'   { return $C_GREY }
        '无文本'     { return $C_GREY }
        'noexe'      { return [System.Drawing.Color]::FromArgb(178, 100, 106) }
        default      { return $C_GREY }
    }
}

# ==== Ren'Py：译文不在外部文件里，而是游戏自带的 game\tl\<语言> 目录 ====
# 扫一个条目 tl 下有没有中文语言包，顺带数出 translate 块数
function Get-RenPyTl([string]$dir) {
    $res = @{ Has = $false; Lang = ''; Blocks = 0; Strings = 0; Files = 0; Rpy = 0; Bytes = 0 }
    $tl = Join-Path $dir 'game\tl'
    if (-not (Test-Path -LiteralPath $tl)) { return $res }
    $zhNames = @('chinese', 'schinese', 'zh', 'zh-cn', 'zh_cn', 'zh-hans', 'zh-hant', 'chs', 'cht', 'cn', '简体', '中文')
    $dirs = @()
    try { $dirs = @(Get-ChildItem -LiteralPath $tl -Directory -Force -ErrorAction SilentlyContinue) } catch { }
    foreach ($d in $dirs) {
        $nm = $d.Name.ToLower()
        $isZh = ($zhNames -contains $nm) -or ($nm -match 'chinese') -or ($nm -match '^zh')
        if (-not $isZh) { continue }
        $res.Has = $true
        if (-not $res.Lang) { $res.Lang = $d.Name }
        $fs = @(Get-ChildItem -LiteralPath $d.FullName -Recurse -File -Force -ErrorAction SilentlyContinue)
        $res.Files += $fs.Count
        foreach ($f in $fs) {
            try { $res.Bytes += $f.Length } catch { }
            if ($f.Extension -ne '.rpy') { continue }
            $res.Rpy += 1
            try {
                $t = [System.IO.File]::ReadAllText($f.FullName)
                $t = $t.Replace("`r`n", "`n").Replace("`r", "`n")
                # 只数对话块；translate chinese strings: 是界面字符串表，不能算剧情译文
                $res.Blocks += ([regex]::Matches($t, '(?m)^\s*translate\s+\S+\s+(?!strings\s*:)\S+\s*:')).Count
                $res.Strings += ([regex]::Matches($t, '(?m)^\s*old\s+')).Count
            } catch { }
        }
        break
    }
    return $res
}

# 抽原文时统计下来的条数，用来算 tl 覆盖率；读不到就当 0
$script:RenPyStat = $null
function Get-RenPyStatCache {
    if ($null -ne $script:RenPyStat) { return $script:RenPyStat }
    $h = @{}
    $p = Join-Path $OutDir 'RenPy抽取统计.json'
    if (Test-Path -LiteralPath $p) {
        try {
            $o = Get-Content -LiteralPath $p -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($e in $o) {
                $s = [string]$e.槽位
                if ($s) { $h[$s] = [int]$e.抽取条数 }
            }
        } catch { }
    }
    $script:RenPyStat = $h
    return $h
}

# Ren'Py 条目的状态：有中文 tl 包 = 已汉化；目录在但块数极少 = 待翻译；没有 = 待翻译
# 结果写进内存缓存（Checker 标记为 renpy-tl），由调用方统一落盘
function Get-RenPyRowState([string]$slot, [string]$dir) {
    $c = Get-StateCache
    if ($c.ContainsKey($slot)) {
        $old = $c[$slot]
        if ([string]$old.Checker -eq 'renpy-tl') {
            $lg0 = [string]$old.Lang
            if ($lg0) { return $lg0 }
        }
    }
    $info = Get-RenPyTl $dir
    $orig = 0
    $st = Get-RenPyStatCache
    if ($st.ContainsKey($slot)) { $orig = [int]$st[$slot] }
    $judge = '日文原文'
    if ($info.Has) {
        if ($info.Blocks -ge 20) {
            $judge = '已是中文'
        } elseif ($orig -gt 0 -and ($info.Blocks * 100.0 / $orig) -ge 30) {
            $judge = '已是中文'
        } elseif ($info.Blocks -eq 0 -and $info.Files -gt 0 -and $info.Rpy -eq 0) {
            # 发布版 tl 只留 .rpyc，数不出块，但有中文包就算已汉化
            $judge = '已是中文'
        }
    }
    $c[$slot] = [pscustomobject]@{
        Lang    = $judge
        Orig    = $orig
        Jp      = 0
        Zh      = $(if ($judge -eq '已是中文') { 100 } else { 0 })
        Trans   = [int]$info.Blocks
        Ts      = (Get-Date).ToString('yyyy-MM-dd HH:mm')
        Checker = 'renpy-tl'
        TlLang  = [string]$info.Lang
        TlFiles = [int]$info.Files
        TlStr   = [int]$info.Strings
        TlMB    = [math]::Round($info.Bytes / 1MB, 2)
    }
    return $judge
}

# 读 RenPy原文.tsv 里某个槽位的原文。整表只扫一次，按槽位缓存在内存
$script:RenPyOrig = $null
function Get-RenPyOrig([string]$slot) {
    if ($null -eq $script:RenPyOrig) { $script:RenPyOrig = @{} }
    if ($script:RenPyOrig.ContainsKey($slot)) { return $script:RenPyOrig[$slot] }
    $h = New-Object System.Collections.Specialized.OrderedDictionary
    $p = Join-Path $OutDir 'RenPy原文.tsv'
    if (Test-Path -LiteralPath $p) {
        $sr = [System.IO.StreamReader]::new($p, [System.Text.Encoding]::UTF8)
        try {
            [void]$sr.ReadLine()  # 表头
            while ($null -ne ($line = $sr.ReadLine())) {
                $cs = $line.Split([char]9)
                if ($cs.Length -lt 7) { continue }
                if ($cs[0] -ne $slot) { continue }
                $k = $cs[5]
                if ($k.Trim().Length -eq 0) { continue }
                if ($h.Contains($k)) { $h[$k] = [int]$h[$k] + 1 } else { $h[$k] = 1 }
            }
        } finally { $sr.Close() }
    }
    $script:RenPyOrig[$slot] = $h
    return $h
}

# 把自带 tl 中文包解成 {原文:译文}。tl 里每块是「# e "原文"」注释 + 下一行「e "译文"」，
# 注释里的引号内容就是源码原文，正好能和抽取出来的原文对上
function Get-RenPyTlTrans([string]$dir) {
    $h = New-Object System.Collections.Specialized.OrderedDictionary
    $info = Get-RenPyTl $dir
    if (-not $info.Has) { return $h }
    $tlDir = Join-Path $dir ('game\tl\' + $info.Lang)
    if (-not (Test-Path -LiteralPath $tlDir)) { return $h }
    $files = @(Get-ChildItem -LiteralPath $tlDir -Recurse -File -Filter *.rpy -ErrorAction SilentlyContinue)
    foreach ($f in $files) {
        try { $t = [System.IO.File]::ReadAllText($f.FullName) } catch { continue }
        $t = $t.Replace("`r`n", "`n").Replace("`r", "`n")
        $pending = $null
        $inBlock = $false
        foreach ($ln in $t.Split("`n")) {
            if ($ln -match '^\s*translate\s+\S+\s+\S+\s*:') { $inBlock = $true; $pending = $null; continue }
            if (-not $inBlock) { continue }
            $tr = $ln.Trim()
            if ($tr.Length -eq 0) { continue }
            if ($tr.StartsWith('#')) {
                $c = $tr.Substring(1).Trim()
                # 注释有两种：'# "原文"' 或 '# "说话人" "原文"'，原文永远是最后一个引号串
                $ms = [regex]::Matches($c, '"((?:\\.|[^"\\])*)"')
                if ($ms.Count -gt 0) { $pending = $ms[$ms.Count - 1].Groups[1].Value } else { $pending = $null }
                continue
            }
            $ms2 = [regex]::Matches($tr, '"((?:\\.|[^"\\])*)"')
            if ($ms2.Count -gt 0 -and $pending -and $pending.Trim().Length -gt 0) { $h[$pending] = $ms2[$ms2.Count - 1].Groups[1].Value }
            $pending = $null
        }
    }
    return $h
}

# 单个条目的状态：先看文件在不在，再看结构认不认得出，最后看有没有抽过文本的记录
# KiriKiri：解包后的原文清单由 KRKR抽取.py 落在 输出\<槽位>_KRKR原文.tsv
function Get-KrkrRowState($r) {
    $slot = [string]$r.槽位
    $tsv = Join-Path $OutDir ("{0}_KRKR原文.tsv" -f $slot)
    if (-not (Test-Path -LiteralPath $tsv)) { return 'nostruct' }
    $lines = 0
    try {
        $sr = [System.IO.StreamReader]::new($tsv, [System.Text.Encoding]::UTF8)
        while ($null -ne $sr.ReadLine()) { $lines++ }
        $sr.Close()
    } catch { return 'nostruct' }
    if (($lines - 1) -le 0) { return 'nostruct' }
    return '日文原文'
}

function Get-RowState($r) {
    $dir = [string]$r.目录
    if (-not (Test-Path -LiteralPath $dir)) { return 'unmounted' }
    if (-not (Test-Path -LiteralPath ([string]$r.主程序))) { return 'noexe' }
    $eng = Get-GameEngine $dir
    if ($eng -eq 'RenPy') { return (Get-RenPyRowState ([string]$r.槽位) $dir) }
    if ($eng -eq 'KiriKiri') { return (Get-KrkrRowState $r) }
    if ($eng -eq '缺失' -or $eng -eq '其他') { return 'nostruct' }
    $c = Get-StateCache
    $k = [string]$r.槽位
    if ($c.ContainsKey($k)) {
        $lg = [string]$c[$k].Lang
        if ($lg) { return $lg }
    }
    return 'undetected'
}

function Set-RowState([string]$slot, [string]$lang, [int]$orig, [int]$jp, [int]$zh, [int]$trans, [string]$checker) {
    $c = Get-StateCache
    # 补丁查询结果跟语言判定是两件事，重算语言时不能把它冲掉
    $pv = ''; $pn = ''; $pt = ''; $pi = $null
    if ($c.ContainsKey($slot)) {
        $old = $c[$slot]
        if ($null -ne $old.PSObject.Properties['Patch']) { $pv = [string]$old.Patch }
        if ($null -ne $old.PSObject.Properties['PatchNote']) { $pn = [string]$old.PatchNote }
        if ($null -ne $old.PSObject.Properties['PatchTs']) { $pt = [string]$old.PatchTs }
        if ($null -ne $old.PSObject.Properties['PatchItems']) { $pi = $old.PatchItems }
    }
    $c[$slot] = [pscustomobject]@{
        Lang       = $lang
        Orig       = $orig
        Jp         = $jp
        Zh         = $zh
        Trans      = $trans
        Ts         = (Get-Date).ToString('yyyy-MM-dd HH:mm')
        Checker    = $checker
        Patch      = $pv
        PatchNote  = $pn
        PatchTs    = $pt
        PatchItems = $pi
    }
    Save-StateCache
}

# 记录「这个游戏在 2DFan 上有没有现成汉化补丁」：1=有 0=确认没有 -1=名字对不上
function Set-RowPatch([string]$slot, [string]$val, [string]$note, $items) {
    $c = Get-StateCache
    $o = $null
    if ($c.ContainsKey($slot)) { $o = $c[$slot] }
    $lang = ''; $orig = 0; $jp = 0; $zh = 0; $tr = 0; $ts = ''; $ck = ''
    if ($null -ne $o) {
        $lang = [string]$o.Lang; $orig = [int]$o.Orig; $jp = [int]$o.Jp
        $zh = [int]$o.Zh; $tr = [int]$o.Trans; $ts = [string]$o.Ts; $ck = [string]$o.Checker
    }
    $c[$slot] = [pscustomobject]@{
        Lang       = $lang
        Orig       = $orig
        Jp         = $jp
        Zh         = $zh
        Trans      = $tr
        Ts         = $ts
        Checker    = $ck
        Patch      = $val
        PatchNote  = $note
        PatchTs    = (Get-Date).ToString('yyyy-MM-dd HH:mm')
        PatchItems = $items
    }
    Save-StateCache
}

# 问后端：这个名字在 2DFan 上有没有现成的汉化/翻译补丁。
# 返回 @{ hit='1|0|-1'; note=''; items=@() }；hit=-1 表示有翻译类条目但标题对不上名字
function Probe-GamePatch([string]$name) {
    $here = $script:RootDir
    if (-not $here) { $here = (Get-Location).Path }
    $finder = Join-Path $here 'patch_finder.py'
    if (-not (Test-Path -LiteralPath $finder)) {
        return @{ hit = '-1'; note = '找不到 patch_finder.py'; items = @() }
    }
    $enc0 = Get-ConsoleEncoding
    Set-ConsoleUtf8
    try {
        $out = Invoke-PatchPy @($finder, '--probe-patch', $name)
    } catch {
        return @{ hit = '-1'; note = ('查询失败：' + $_.Exception.Message); items = @() }
    } finally {
        Restore-ConsoleEncoding $enc0
    }
    $line = ''
    foreach ($l in ($out -split "`n")) { if ($l.TrimStart().StartsWith('{')) { $line = $l.Trim() } }
    if (-not $line) { return @{ hit = '-1'; note = '没拿到结果'; items = @() } }
    try { $j = $line | ConvertFrom-Json } catch { return @{ hit = '-1'; note = '结果解析失败'; items = @() } }
    return @{ hit = [string]$j.hit; note = [string]$j.note; items = @($j.items) }
}

# 清掉清单里目录已经不存在的条目：先备份原清单，再整份重写
function Write-PrunedManifest([object[]]$rows) {
    $keep = @()
    $dead = 0
    $noDir = 0
    foreach ($r in $rows) {
        # 目录字段可能为空或缺失：Test-Path 传空串会直接抛 ParameterArgumentValidationError，
        # 一个坏条目就能让整轮清理崩掉。空目录按「保留」处理，绝不误删用户条目。
        $dir = ''
        try { $dir = [string]$r.目录 } catch { $dir = '' }
        if (-not $dir) { $keep += $r; $noDir++; continue }
        if (Test-Path -LiteralPath $dir) { $keep += $r } else { $dead++ }
    }
    if ($dead -eq 0) { return @{ Dead = 0; Keep = @($rows).Count; NoDir = $noDir; Path = '' } }
    $mf = Join-Path $OutDir '主程序清单_最新.json'
    $bak = Join-Path $OutDir ("主程序清单_清理前_{0}.json" -f (Get-Date).ToString('yyyyMMdd-HHmmss'))
    if (Test-Path -LiteralPath $mf) { Copy-Item -LiteralPath $mf -Destination $bak -Force }
    if ($keep.Count -eq 0) {
        $json = '[]'
    } else {
        $json = $keep | ConvertTo-Json -Depth 5
        if ($keep.Count -eq 1) { $json = '[' + $json + ']' }
    }
    [System.IO.File]::WriteAllText($mf, $json, (New-Object System.Text.UTF8Encoding($true)))
    return @{ Dead = $dead; Keep = $keep.Count; NoDir = $noDir; Path = $bak }
}

# 渲染工具：做成顶层函数，从窗体的 Tag 里取数据。
# 原因：PowerShell 的脚本块在 WinForms 回调里不保留定义时的局部变量，
# 事件里只能靠 $s.FindForm() 这种自取引用的方式，才不会一触发就报 "无法调用 Null 值"。

# ============================================================
# 统一反馈层（A + C 合并实现）
#   按钮          = 状态位：Active 提亮 + 短状态词，回答「点生效了吗」
#   hero 进度标签 = 进度位：x/y，回答「跑到哪儿了」
#   底部 hint 行  = 结果播报位：阶段与结果，回答「最后结果如何」
# 铁律：反馈层一旦接管这两行，自动刷新（Update-Chips / Update-GameList）
#       就不得再改写它们——这正是以前「体检完成」刚显示就被覆盖掉的那个 bug。
# 三个按钮（清理失效 / 一键体检 / 查补丁）共用这一套通道，不再各写各的。
# ============================================================

# 取窗体上的反馈状态。状态一律放 Tag，事件回调不依赖闭包变量。
function Get-Fb($form) {
    if ($null -eq $form) { return $null }
    $t = $form.Tag
    if ($null -eq $t) { return $null }
    return $t
}

# hero 进度位（x/y）。颜色可选，传 null 表示不动颜色。
function Set-FbProg($form, [string]$text, $color) {
    $t = Get-Fb $form
    if ($null -eq $t -or $null -eq $t.Prog) { return }
    $t.Prog.Text = $text
    if ($null -ne $color) { $t.Prog.ForeColor = $color }
}

# 底部播报位（阶段 / 结果）。hold=true = 这两行归反馈层所有，自动刷新不得覆盖。
function Set-FbHint($form, [string]$text, [bool]$hold, $color) {
    $t = Get-Fb $form
    if ($null -eq $t -or $null -eq $t.Hint) { return }
    $t.Hint.Text = $text
    if ($null -ne $color) { $t.Hint.ForeColor = $color }
    $t.FbHold = $hold
}

# 用户主动操作（搜索 / 切标签 / 右键 / 双击）时，把这两行交还常规提示。
# 运行中不动：不能让用户的一次点击把正在跑的进度提示冲掉。
function Release-FbHold($form) {
    $t = Get-Fb $form
    if ($null -eq $t) { return }
    if ($t.FbBusy) { return }
    $t.FbHold = $false
}

# 进入运行态：按钮点亮 + 换成短状态词。
# 按钮只有 104px 宽，长文案必被挤到 7px 字号下限还溢出，
# 所以按钮只放 3 字状态词，数字与当前对象一律下沉到 hero 进度位与底部播报位。
function Start-FbRun($form, [string]$mode, [string]$btnText, [string]$hintText) {
    $t = Get-Fb $form
    if ($null -eq $t) { return }
    $t.FbMode = $mode
    $t.FbBusy = $true
    $t.FbHold = $true
    $t.FbCurItem = ''
    $btn = $null
    if ($mode -eq 'scan') { $btn = $t.BtnScan }
    elseif ($mode -eq 'patch') { $btn = $t.BtnPatch }
    elseif ($mode -eq 'clean') { $btn = $t.BtnClean }
    if ($null -ne $btn) {
        $t.FbBtn = $btn
        $t.FbBtnText = [string]$btn.TextMain
        $btn.TextMain = $btnText
        $btn.Active = $true
        $btn.Invalidate()
    }
    # 进度位交给调用方写（体检/查补丁会立刻写 x/y；清理是瞬时动作，别把常驻的「N 条还没体检」抹掉）
    Set-FbHint $form $hintText $true $C_GOLD
}

# 运行中刷新进度：只动 hero 进度位
function Update-FbProg($form, [string]$text) {
    $t = Get-Fb $form
    if ($null -eq $t -or -not $t.FbBusy) { return }
    Set-FbProg $form $text $C_GOLD
}

# 运行中播报「当前在处理谁」：只动底部播报位。name 用来去重，避免每帧重刷文字。
function Update-FbItem($form, [string]$name, [string]$text) {
    $t = Get-Fb $form
    if ($null -eq $t -or -not $t.FbBusy) { return }
    $t.FbCurItem = $name
    Set-FbHint $form $text $true $C_GOLD
}

# 结束运行态：按钮复原 + 播报最终结果。ok=false 用警示色。
function Stop-FbRun($form, [string]$progText, [string]$hintText, [bool]$ok) {
    $t = Get-Fb $form
    if ($null -eq $t) { return }
    $t.FbBusy = $false
    $t.FbMode = ''
    $btn = $t.FbBtn
    if ($null -ne $btn) {
        if ($t.FbBtnText) { $btn.TextMain = [string]$t.FbBtnText }
        $btn.Active = $false
        $btn.Invalidate()
        $t.FbBtn = $null
        $t.FbBtnText = ''
    }
    $col = $C_GOLD
    if (-not $ok) { $col = $C_CRIMSON }
    # progText 传空 = 这一步没有进度指标，进度位保持原样
    if ($progText) { Set-FbProg $form $progText $col }
    Set-FbHint $form $hintText $true $col
}

# 取一个条目的显示名（底部播报用）：先查标题缓存，退回目录名
function Get-FbName($form, $row, [string]$slot) {
    $t = Get-Fb $form
    $nm = ''
    if ($null -ne $t -and $null -ne $t.TitleMap -and $t.TitleMap.ContainsKey($slot)) { $nm = [string]$t.TitleMap[$slot] }
    if (-not $nm -and $null -ne $row) {
        $d = [string]$row.目录
        $sp = $d.LastIndexOfAny([char[]]@('\', '/'))
        if ($sp -ge 0 -and $sp -lt $d.Length - 1) { $nm = $d.Substring($sp + 1) } else { $nm = $d }
    }
    if (-not $nm) { $nm = $slot }
    return $nm
}

function Update-Chips($form) {
    if ($null -eq $form) { return }
    $tag = $form.Tag
    if ($null -eq $tag -or $null -eq $tag.Chips) { return }
    $sm = $tag.StateMap
    if ($null -eq $sm) { return }
    $cnt = @{}
    $cnt['全部'] = 0
    foreach ($r in $tag.Rows) {
        $cnt['全部']++
        $lb = Get-StateBucket ([string]$sm[[string]$r.槽位])
        if ($cnt.ContainsKey($lb)) { $cnt[$lb] = $cnt[$lb] + 1 } else { $cnt[$lb] = 1 }
    }
    foreach ($k in $tag.Chips.Keys) {
        $chip = $tag.Chips[$k]
        $n = 0
        if ($cnt.ContainsKey($k)) { $n = $cnt[$k] }
        $chip.Text = "$k $n"
        if ([string]$tag.Filter -eq $k) {
            $chip.BackColor = $C_PANEL_HI
            $chip.ForeColor = $C_GOLD
        } else {
            $chip.BackColor = $C_DARK_BTN
            $chip.ForeColor = $C_GREY
        }
    }
    if ($null -ne $tag.Hint2) {
        $dead = 0
        foreach ($k in $sm.Keys) { if ([string]$sm[$k] -eq 'unmounted') { $dead++ } }
        $s2 = "  正在显示 " + $tag.List.Items.Count + " / " + $tag.Rows.Count + " 条　·　『原文』= 能翻的句子数　·　『译文』= 现成译文（Ren'Py 显示 tl 块数）"
        if ($dead -gt 0) { $s2 += "　·　$dead 条目录已不在" }
        $tag.Hint2.Text = $s2
    }
    # 进度位归反馈层管：体检/查补丁在跑、或刚跑完要留住结果时，自动刷新都不许覆盖
    if ($null -ne $tag.Prog -and -not $tag.Scanning -and -not $tag.Patching -and -not [bool]$tag.FbHold) {
        $und = 0
        if ($cnt.ContainsKey('未检测')) { $und = $cnt['未检测'] }
        if ($und -gt 0) { $tag.Prog.Text = "$und 条还没体检" } else { $tag.Prog.Text = "" }
        $tag.Prog.ForeColor = $C_GREY
    }
}

# ---- 2DFan 封面缩略图：磁盘缓存 + 内存缓存。图床有防盗链，必须带 Referer ----
$script:CoverCache = @{}
$script:CoverFail = @{}
function Get-CoverImage([string]$sid, [string]$url) {
    if (-not $sid -or -not $url) { return $null }
    if ($script:CoverCache.ContainsKey($sid)) { return $script:CoverCache[$sid] }
    if ($script:CoverFail.ContainsKey($sid)) { return $null }
    $dir = Join-Path $script:RootDir '输出\封面缓存'
    $p = Join-Path $dir ($sid + '.jpg')
    if (-not (Test-Path -LiteralPath $p)) {
        try {
            if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
            $hd = @{
                'User-Agent' = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/120.0 Safari/537.36'
                'Referer'    = 'https://2dfan.com/'
            }
            $u2 = $url -replace 'packages/normal_', 'packages/thumb_'
            Invoke-WebRequest -Uri $u2 -OutFile $p -TimeoutSec 15 -UseBasicParsing -Headers $hd | Out-Null
        } catch {
            $script:CoverFail[$sid] = $true
            return $null
        }
    }
    try {
        $fs = [System.IO.File]::OpenRead($p)
        $ms = New-Object System.IO.MemoryStream
        $fs.CopyTo($ms)
        $fs.Close()
        $ms.Position = 0
        $img = [System.Drawing.Image]::FromStream($ms)
        $script:CoverCache[$sid] = $img
        return $img
    } catch {
        $script:CoverFail[$sid] = $true
        return $null
    }
}

function Update-GameList($form, [string]$kw) {
    if ($null -eq $form) { return }
    $tag = $form.Tag
    if ($null -eq $tag -or $null -eq $tag.List) { return }
    $lv = $tag.List
    $kw = [string]$kw
    $flt = [string]$tag.Filter
    if (-not $flt) { $flt = '全部' }
    $bad = 0
    $glSw = [System.Diagnostics.Stopwatch]::StartNew()
    $glCold = ($null -eq $tag.StateMap)

    # 状态/引擎/译文一次算好，输入筛选时只读缓存——否则每敲一个字都要扫上百个目录
    if ($null -eq $tag.StateMap) {
        $sm = @{}
        $em = @{}
        $tm = @{}
        $hm = @{}
        $c = Get-StateCache
        $tc = Get-TitleCache
        $titleDirty = $false
        $stateDirty = $false
        foreach ($r in $tag.Rows) {
            $slot = [string]$r.槽位
            $dir = [string]$r.目录
            # 目录存在性只判一次，后面引擎/状态/译文/标题全部复用。
            # 原来一行要跑 4~5 次 Test-Path（每次约 0.4ms），还把 Get-GameEngine 扫了两遍
            # （一次在这里、一次在 Get-RowState 里），冷启动扫描 62 行约 880ms。
            $exists = [System.IO.Directory]::Exists($dir)
            if ($exists) { $eng = Get-GameEngine $dir } else { $eng = '缺失' }
            $em[$slot] = $eng
            # 状态判定与 Get-RowState 同逻辑，只是复用上面已经算好的 $exists / $eng
            if (-not $exists) {
                $st = 'unmounted'
            } else {
                $exe = [string]$r.主程序
                if (-not ([System.IO.File]::Exists($exe) -or [System.IO.Directory]::Exists($exe))) {
                    $st = 'noexe'
                } elseif ($eng -eq 'RenPy') {
                    $st = Get-RenPyRowState $slot $dir
                } elseif ($eng -eq 'KiriKiri') {
                    $st = Get-KrkrRowState $r
                } elseif ($eng -eq '缺失' -or $eng -eq '其他') {
                    $st = 'nostruct'
                } elseif ($c.ContainsKey($slot) -and [string]$c[$slot].Lang) {
                    $st = [string]$c[$slot].Lang
                } else {
                    $st = 'undetected'
                }
            }
            $sm[$slot] = $st
            # Ren'Py 的状态是现扫 tl 目录得出的，扫完要落盘，否则下次开列表又扫一遍
            if ($eng -eq 'RenPy') { $stateDirty = $true }
            if ($c.ContainsKey($slot) -and $null -ne $c[$slot].Trans) {
                $tm[$dir] = [int]$c[$slot].Trans
            } elseif ($exists) {
                # 一次目录遍历代替 3 次 Get-ChildItem -Recurse -Depth 2（实测这段占扫描的大头）
                try { $tm[$dir] = [Scarlet.GameListPerf]::CountTransFiles($dir) } catch { $tm[$dir] = 0 }
            } else { $tm[$dir] = 0 }
            # 标题也顺手取：缓存过的直接读，没缓存过的现查一次再落盘
            if ($tc.ContainsKey($slot)) {
                $hm[$slot] = [string]$tc[$slot].Title
            } else {
                if ($exists) {
                    $gt = Get-GameTitle $dir $eng
                } else {
                    $gt = @{ Title = ''; Src = '' }
                }
                $hm[$slot] = [string]$gt.Title
                $tc[$slot] = [pscustomobject]@{ Title = $gt.Title; Src = $gt.Src }
                $titleDirty = $true
            }
        }
        if ($titleDirty) { Save-TitleCache }
        if ($stateDirty) { Save-StateCache }
        $tag.StateMap = $sm
        $tag.EngMap = $em
        $tag.TransCount = $tm
        $tag.TitleMap = $hm
        Write-GameListTrace ('  scan-ms=' + $glSw.ElapsedMilliseconds)
    }
    $sm = $tag.StateMap
    $em = $tag.EngMap
    $tm = $tag.TransCount
    $hm = $tag.TitleMap
    $glT1 = $glSw.ElapsedMilliseconds

    # 过滤 + 排序：待翻译和未检测排在前面，能干的活先看见
    $arr = @()
    foreach ($r in $tag.Rows) {
        $slot = [string]$r.槽位
        $dir = [string]$r.目录
        $name = $dir
        $sp = $name.LastIndexOfAny([char[]]@('\', '/'))
        if ($sp -ge 0 -and $sp -lt $name.Length - 1) { $name = $name.Substring($sp + 1) }
        if (-not $name) { $name = $dir }
        if ($kw -and ("$slot $name" -notmatch [regex]::Escape($kw))) { continue }
        $st = [string]$sm[$slot]
        if ($flt -ne '全部' -and (Get-StateBucket $st) -ne $flt) { continue }
        $tt = ''
        if ($hm -and $hm.ContainsKey($slot)) { $tt = [string]$hm[$slot] }
        $arr += [pscustomobject]@{ R = $r; Slot = $slot; Name = $name; St = $st; Rank = (Get-StateRank $st); Title = $tt }
    }
    if ($arr.Count -gt 1) { $arr = @($arr | Sort-Object Rank, Slot) }
    $glT2 = $glSw.ElapsedMilliseconds

    # 填充阶段：两个缓存各取一次（原来每行取 4 次），封面 sid/url 直接写进 GameRowItem 字段
    # （原来每行两次 Add-Member，等于两次 PSObject 包装；绘制时还要再反射查一遍）。
    $cState = Get-StateCache
    $tc2 = Get-TitleCache
    $lv.BeginUpdate()
    try {
        $lv.Items.Clear()
        foreach ($x in $arr) {
            try {
                $r = $x.R
                $dir = [string]$r.目录
                $it = New-Object Scarlet.GameRowItem("● " + (Get-StateLabel $x.St))
                $it.SubItems[0].Tag = [string]$x.St
                $ent = $null
                if ($cState.ContainsKey($x.Slot)) { $ent = $cState[$x.Slot] }
                $pv = ''
                if ($null -ne $ent -and $null -ne $ent.PSObject.Properties['Patch']) { $pv = [string]$ent.Patch }
                $ptxt = switch ($pv) { '1' { '有' } '0' { '—' } '-1' { '?' } default { '' } }
                [void]$it.SubItems.Add($ptxt)
                $it.SubItems[1].Tag = $pv
                # 封面缩略图：从补丁条目里带出来的 sid / cover，自绘时按 sid 查内存缓存
                $csid = ''
                $curl = ''
                if ($null -ne $ent -and $null -ne $ent.PSObject.Properties['PatchItems']) {
                    # PatchItems 的值可能是 null：@($null) 在 PowerShell 里得到的是
                    # 「长度 1、元素为 null」的数组，$pis[0] 于是是 null，
                    # 再取 $null.PSObject.Properties['sid'] 就抛「无法对 Null 数组进行索引」，
                    # 整条记录被下面的 catch 吞掉 —— 表现为这个游戏在清单页里凭空消失。
                    foreach ($p0 in @($ent.PatchItems)) {
                        if ($null -eq $p0) { continue }
                        if ($null -ne $p0.PSObject.Properties['sid']) { $csid = [string]$p0.sid }
                        if ($null -ne $p0.PSObject.Properties['cover']) { $curl = [string]$p0.cover }
                        break
                    }
                }
                $it.CoverSid = $csid
                $it.CoverUrl = $curl
                [void]$it.SubItems.Add($x.Slot)
                $disp = $x.Name
                if ($x.Title) { $disp = $x.Title }
                [void]$it.SubItems.Add($disp)
                [void]$it.SubItems.Add([string]$em[$x.Slot])
                $nOrig = 0
                if ($null -ne $ent -and $null -ne $ent.Orig) { $nOrig = [int]$ent.Orig }
                [void]$it.SubItems.Add($(if ($nOrig -gt 0) { "$nOrig" } else { '—' }))
                $nT = 0
                if ($tm.ContainsKey($dir)) { $nT = [int]$tm[$dir] }
                if ($em[$x.Slot] -eq 'RenPy') {
                    # Ren'Py 的“译文”就是 tl 中文包里的 translate 块数
                    [void]$it.SubItems.Add($(if ($nT -gt 0) { "$nT 块" } else { '—' }))
                } else {
                    [void]$it.SubItems.Add($(if ($nT -gt 0) { "$nT 个" } else { '—' }))
                }
                [void]$it.SubItems.Add([string]$r.大小MB)
                $it.ForeColor = Get-StateColor $x.St
                $it.Tag = $r
                $it.Name = $dir
                $tip = "槽位 $($x.Slot)　·　$([string]$em[$x.Slot])　·　$(Get-StateLabel $x.St)"
                if ($x.Title -and $tc2.ContainsKey($x.Slot) -and [string]$tc2[$x.Slot].Src) {
                    $tip += "`n标题取自 $([string]$tc2[$x.Slot].Src)：$($x.Title)"
                } else {
                    $tip += "`n没读到游戏标题，这一列显示的是目录名"
                }
                if ($null -ne $ent) {
                    $e = $ent
                    if ($e.Orig) { $tip += "`n原文 $($e.Orig) 条　假名 $($e.Jp)%　汉字 $($e.Zh)%　判定时间 $($e.Ts)" }
                    if ($null -ne $e.PSObject.Properties['Patch'] -and [string]$e.Patch) {
                        $tip += "`n补丁：" + [string]$e.PatchNote
                        if ([string]$e.PatchTs) { $tip += "（$($e.PatchTs) 查的）" }
                        foreach ($pi in @($e.PatchItems)) {
                            if ($pi -and $pi.title) { $tip += "`n  · [" + [string]$pi.typ + "] " + [string]$pi.title }
                        }
                        # 「?」的时候最需要这个：2DFan 认为你可能要点的是哪部作品
                        $subSeen = @()
                        foreach ($pi in @($e.PatchItems)) {
                            if ($pi -and $pi.sub -and $subSeen -notcontains [string]$pi.sub) { $subSeen += [string]$pi.sub }
                        }
                        if ($subSeen.Count -gt 0) { $tip += "`n  对到的是：" + ($subSeen -join '　/　') }
                    }
                    if ([string]$e.Checker -eq 'renpy-tl') {
                        if ([string]$e.TlLang) {
                            $tip += "`n自带语言包 game\tl\$($e.TlLang)：$($e.TlFiles) 个文件 / $($e.TlMB) MB"
                        } else {
                            $tip += "`ngame\tl 下没有中文语言包，启动是原文字幕"
                        }
                    }
                }
                $tip += "`n`n$dir"
                if ($x.St -eq 'noexe') { $tip += "`n`n主程序不在了：" + [string]$r.主程序 }
                $tip += "`n`n右键：检测语言 / 导出待译清单 / 导入译文对照"
                $it.ToolTipText = $tip
                [void]$lv.Items.Add($it)
            } catch { $bad++ }
        }

    } finally { $lv.EndUpdate() }
    $glT3 = $glSw.ElapsedMilliseconds
    Write-GameListTrace ("  updatelist cold=$glCold rows=$($arr.Count) scan=$glT1 filter=$($glT2 - $glT1) fill=$($glT3 - $glT2) total=$glT3")

    # 底部播报位同样归反馈层管：结果播报期间不许被这行常规提示冲掉
    if ($null -ne $tag.Hint -and -not [bool]$tag.FbHold) {
        $t = "双击一行 = 启动游戏　·　右键一行 = 翻译 / 对照 / 检测　·　点上面的标签只留一类"
        if ($bad -gt 0) { $t += "　（$bad 条读不了）" }
        $tag.Hint.Text = $t
        $tag.Hint.ForeColor = [System.Drawing.Color]::FromArgb(178, 170, 184)
    }
    Update-Chips $form
}

function Update-CompareList($form, [string]$kw) {
    if ($null -eq $form) { return }
    $tag = $form.Tag
    if ($null -eq $tag) { return }
    $lv = $tag.List
    if ($null -eq $lv) { return }
    $orig = $tag.Orig
    $trans = $tag.Trans
    $kw = [string]$kw
    $lv.BeginUpdate()
    try {
        $lv.Items.Clear()
        $shown = 0
        foreach ($k in $orig.Keys) {
            $tv = ''
            if ($trans.Contains($k)) { $tv = [string]$trans[$k] }
            if ($kw -and ("$k $tv" -notmatch [regex]::Escape($kw))) { continue }
            $it2 = New-Object System.Windows.Forms.ListViewItem($k)
            if ($tv.Trim().Length -eq 0) {
                [void]$it2.SubItems.Add('—')
                $it2.ForeColor = $C_GREY
            } else {
                [void]$it2.SubItems.Add($tv)
            }
            # 列宽有限，长句靠悬停看全文
            $it2.ToolTipText = $k + $(if ($tv.Trim().Length -gt 0) { "`n→ " + $tv } else { '' })
            [void]$lv.Items.Add($it2)
            $shown++
            if ($shown -ge 4000) { break }
        }
    } finally { $lv.EndUpdate() }
}

# 对照窗：左原文右译文，缺失的灰显破折号；顶部统计与搜索
# ---- 部署补丁：备份后部署 / 直接覆盖 两种方式 ----
function Get-PatchEntries {
    $dlDir = Join-Path $script:RootDir '补丁下载'
    $man = Join-Path $dlDir '下载清单.json'
    $list = @()
    if (Test-Path -LiteralPath $man) {
        try {
            $j = Get-Content -Raw -LiteralPath $man -Encoding UTF8 | ConvertFrom-Json
            foreach ($e in @($j)) {
                if (-not $e.path -or -not (Test-Path -LiteralPath $e.path)) { continue }
                $list += [pscustomobject]@{
                    Path = [string]$e.path; File = [string]$e.file
                    Game = [string]$e.game; Sid = [string]$e.sid
                    Patch = [string]$e.patch; Password = [string]$e.password
                    Size = [long]$e.size; Time = [string]$e.time
                    Source = [string]$e.source
                }
            }
        } catch { }
    }
    if ($list.Count -eq 0) {
        $last = Join-Path $dlDir '.last.json'
        if (Test-Path -LiteralPath $last) {
            try {
                $j = Get-Content -Raw -LiteralPath $last -Encoding UTF8 | ConvertFrom-Json
                if ($j.path -and (Test-Path -LiteralPath $j.path)) {
                    $list += [pscustomobject]@{
                        Path = [string]$j.path
                        File = [System.IO.Path]::GetFileName([string]$j.path)
                        Game = [string]$j.game; Sid = [string]$j.sid
                        Patch = [string]$j.title; Password = [string]$j.password
                        Size = (Get-Item -LiteralPath $j.path).Length
                        Time = ''; Source = ''
                    }
                }
            } catch { }
        }
    }
    return $list
}

function Find-GameDir([string]$seed, [string]$game) {
    if (-not $seed -or -not (Test-Path -LiteralPath $seed)) { return '' }
    $key = (($game -split '[ 　~～]')[0]).Trim()
    if (-not $key) { return '' }
    if ($key.Length -gt 8) { $key = $key.Substring(0, 8) }
    $hits = @(Get-ChildItem -LiteralPath $seed -Directory -ErrorAction SilentlyContinue |
              Where-Object { $_.Name -like "*$key*" })
    if ($hits.Count -eq 0) {
        $hits = @(Get-ChildItem -LiteralPath $seed -Directory -Recurse -Depth 1 -ErrorAction SilentlyContinue |
                  Where-Object { $_.Name -like "*$key*" })
    }
    if ($hits.Count -gt 1) {
        # 多个同名候选：优先含 .xp3 的那个（更像游戏本体）
        $deep = @($hits | Where-Object {
                    @(Get-ChildItem -LiteralPath $_.FullName -Filter '*.xp3' -File -ErrorAction SilentlyContinue).Count -gt 0
                 })
        if ($deep.Count -eq 1) { return $deep[0].FullName }
    }
    if ($hits.Count -ge 1) { return $hits[0].FullName }
    return ''
}

function Invoke-DeployArc($entry, [string]$gameDir, [string]$mode) {
    $arc = [string]$entry.Path
    $pw = [string]$entry.Password
    $tmp = Join-Path $env:TEMP ('patchdeploy_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    $bz = $null
    foreach ($c in @('D:\bandizip\bz.exe', 'C:\Program Files\Bandizip\bz.exe',
                     'C:\Program Files (x86)\Bandizip\bz.exe')) {
        if (Test-Path -LiteralPath $c) { $bz = $c; break }
    }
    $cmd = Get-Command 'bz' -ErrorAction SilentlyContinue
    if (-not $bz -and $cmd) { $bz = $cmd.Source }
    try {
        if ($bz) {
            # RAR5 / 加密包只能靠 Bandizip；bz 只接受 -p:<密码>，输出目录靠工作目录
            Push-Location $tmp
            try {
                $bzArgs = @('x', '-aoa', '-y')
                if ($pw) { $bzArgs += ('-p:' + $pw) }
                $bzArgs += $arc
                & $bz @bzArgs 2>&1 | Out-Null
                if ($LASTEXITCODE -ne 0) { throw ('Bandizip 解压失败，退出码 ' + $LASTEXITCODE) }
            } finally { Pop-Location }
        } else {
            & tar.exe -xf $arc -C $tmp 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) { throw ('tar 解压失败（RAR5 或加密包需装 Bandizip），退出码 ' + $LASTEXITCODE) }
        }
    } catch {
        Show-AppMessageBox("解压失败：`n" + $_.Exception.Message, '部署') | Out-Null
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
        return
    }

    $items = @(Get-ChildItem -LiteralPath $tmp -Force)
    $root = $tmp
    if ($items.Count -eq 1 -and $items[0].PSIsContainer) {
        $root = $items[0].FullName
        # 多版本包（如 chatgpt3.5 / Deepseek 两个 patch）：只能选一个装
        $subs = @(Get-ChildItem -LiteralPath $root -Directory -Force |
                  Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'patch.xp3') })
        if ($subs.Count -ge 2) {
            $names = @($subs | ForEach-Object { '  ' + $_.Name })
            $ownerW = [System.Windows.Forms.Form]::ActiveForm
            $pickMsg = ("这一包里有 $($subs.Count) 个版本，只能挑一个装：`n`n" + ($names -join "`n") +
                        "`n`n是 = 装第一个`n否 = 装第二个`n取消 = 不装")
            $pick = if ($ownerW) {
                Show-AppMessageBox($ownerW, $pickMsg, '多版本补丁', 'YesNoCancel', 'Question')
            } else {
                Show-AppMessageBox($pickMsg, '多版本补丁', 'YesNoCancel', 'Question')
            }
            if ($pick -eq 'Cancel') {
                Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
                return
            }
            $root = if ($pick -eq 'Yes') { $subs[0].FullName } else { $subs[1].FullName }
        }
    }
    $files = @(Get-ChildItem -LiteralPath $root -Recurse -File -Force)
    if ($files.Count -eq 0) {
        Show-AppMessageBox('解压出来没有文件。', '部署') | Out-Null
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
        return
    }

    $bak = Join-Path $gameDir ('_补丁部署备份_' + (Get-Date -Format 'yyyyMMdd_HHmmss'))
    $copied = 0
    $backed = 0
    $lines = @()
    foreach ($f in $files) {
        $rel = $f.FullName.Substring($root.Length).TrimStart('\')
        $dst = Join-Path $gameDir $rel
        if (Test-Path -LiteralPath $dst) {
            if ($mode -eq 'Yes') {
                $b = Join-Path $bak $rel
                $bd = Split-Path -Parent $b
                if (-not (Test-Path -LiteralPath $bd)) { New-Item -ItemType Directory -Path $bd -Force | Out-Null }
                Copy-Item -LiteralPath $dst -Destination $b -Force
                $backed++
            }
        } else {
            $dd = Split-Path -Parent $dst
            if (-not (Test-Path -LiteralPath $dd)) { New-Item -ItemType Directory -Path $dd -Force | Out-Null }
        }
        Copy-Item -LiteralPath $f.FullName -Destination $dst -Force
        $copied++
        $lines += ('  ' + $rel)
    }
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue

    $msg = "部署完成：$copied 个文件`n"
    if ($mode -eq 'Yes') { $msg += "备份：$backed 个同名文件 → $bak`n" } else { $msg += "（未备份，直接覆盖）`n" }
    if ($lines.Count -le 12) { $msg += "`n" + ($lines -join "`n") }
    else { $msg += "`n" + (($lines[0..11]) -join "`n") + "`n  ……共 $($lines.Count) 个" }
    $ownerW2 = [System.Windows.Forms.Form]::ActiveForm
    if ($ownerW2) {
        Show-AppMessageBox($ownerW2, $msg, '部署结果') | Out-Null
    } else {
        Show-AppMessageBox($msg, '部署结果') | Out-Null
    }
    Append-Log ("部署补丁：{0} → {1}（{2} 个文件）" -f [System.IO.Path]::GetFileName($arc), $gameDir, $copied)
}

function Invoke-DeployPatch([string]$rootHint, $ownerForm = $null) {
    $list = @(Get-PatchEntries)
    if ($list.Count -eq 0) {
        $msg = "补丁下载文件夹里还没有可装的包。`n`n先在候选窗里双击一条下载。"
        if ($ownerForm) {
            Show-AppMessageBox($ownerForm, $msg, '部署') | Out-Null
        } else {
            Show-AppMessageBox($msg, '部署') | Out-Null
        }
        return
    }

    $f = New-Object System.Windows.Forms.Form
    $f.Text = '装补丁：选包 + 认游戏目录'
    $f.ClientSize = New-Object System.Drawing.Size(660, 430)
    $f.StartPosition = 'CenterParent'
    $f.FormBorderStyle = 'FixedDialog'
    $f.MaximizeBox = $false
    $f.MinimizeBox = $false
    $f.BackColor = $C_RAIL
    $f.ForeColor = $C_INK

    $lTitle = New-Object System.Windows.Forms.Label
    $lTitle.Text = '① 选一个补丁（左边写的是它属于哪个游戏）'
    $lTitle.SetBounds(16, 10, 500, 22)
    $lTitle.ForeColor = $C_GOLD
    $f.Controls.Add($lTitle)

    # 主题列表替代系统 ListBox：原生那个是系统蓝选中 + 灰白滚动条 + 灰蓝边框，跟暗底界面不搭。
    # API 与原生一致（Items / SelectedIndex / SelectedIndexChanged），调用方不用改。
    $lb = New-Object Scarlet.ThemedListBox
    $lb.SetBounds(16, 36, 626, 170)
    $lb.BackColor = $C_PANEL
    $lb.ForeColor = $C_INK
    $lb.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5)
    foreach ($e in $list) {
        $gname = if ($e.Game) { $e.Game } else { '（这个包没标注游戏）' }
        $lb.Items.Add(('{0}　—　{1}' -f $gname, $e.File)) | Out-Null
    }
    $lb.SelectedIndex = 0
    $f.Controls.Add($lb)

    $lInfo = New-Object System.Windows.Forms.Label
    $lInfo.SetBounds(16, 214, 626, 40)
    $lInfo.ForeColor = $C_GREY
    $f.Controls.Add($lInfo)

    $lDir = New-Object System.Windows.Forms.Label
    $lDir.Text = '② 装到哪个游戏目录'
    $lDir.SetBounds(16, 258, 300, 22)
    $lDir.ForeColor = $C_GOLD
    $f.Controls.Add($lDir)

    $tbDir = New-Object System.Windows.Forms.TextBox
    $tbDir.SetBounds(16, 282, 520, 26)
    $tbDir.BackColor = $C_PANEL
    $tbDir.ForeColor = $C_INK
    $tbDir.BorderStyle = 'FixedSingle'
    $f.Controls.Add($tbDir)

    $browse = New-Object System.Windows.Forms.Button
    $browse.Text = '浏览…'
    $browse.SetBounds(544, 281, 98, 28)
    $browse.Add_Click({
        $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
        $dlg.Description = '选这个补丁要装进去的游戏目录（有 .xp3 的那一层）'
        if ($tbDir.Text -and (Test-Path -LiteralPath $tbDir.Text)) { $dlg.SelectedPath = $tbDir.Text }
        if ($dlg.ShowDialog() -eq 'OK') { $tbDir.Text = $dlg.SelectedPath }
    })
    $f.Controls.Add($browse)

    $hint = New-Object System.Windows.Forms.Label
    $hint.Text = "自动认目录：按补丁所属游戏名，在「游戏根目录」下面找同名文件夹；找不到就点「浏览…」手动指定。"
    $hint.SetBounds(16, 314, 626, 22)
    $hint.ForeColor = $C_GREY
    $f.Controls.Add($hint)

    $update = {
        if ($lb.SelectedIndex -lt 0) { return }
        $e = $list[$lb.SelectedIndex]
        $sz = if ($e.Size -gt 0) { '{0:N1} MB' -f ($e.Size / 1MB) } else { '未知' }
        $pwtxt = if ($e.Password) { '压缩包密码：' + $e.Password + '（会自动带上）' } else { '压缩包密码：无' }
        $lInfo.Text = ('大小 {0}　{1}　下载于 {2}　所属游戏 sid {3}' -f $sz, $pwtxt, ($e.Time -replace '^$', '未知'), $e.Sid)
        if (-not $tbDir.Text) {
            $guess = Find-GameDir $rootHint $e.Game
            if ($guess) { $tbDir.Text = $guess }
        }
    }
    $lb.add_SelectedIndexChanged($update)
    & $update

    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = '开始安装'
    $ok.SetBounds(416, 372, 112, 32)
    $ok.Add_Click({
        if ($lb.SelectedIndex -lt 0) { return }
        $e = $list[$lb.SelectedIndex]
        $dir = $tbDir.Text.Trim()
        if (-not $dir -or -not (Test-Path -LiteralPath $dir)) {
            Show-AppMessageBox($f, '先指定一个存在的游戏目录。', '装补丁') | Out-Null
            return
        }
        $mode = Show-AppMessageBox(
            $f,
            ("要装的包：" + $e.File + "`n目标目录：" + $dir + "`n`n" +
             "是 = 先备份同名文件再覆盖（推荐）`n否 = 不备份，直接覆盖`n取消 = 不装"),
            '确认', 'YesNoCancel', 'Question')
        if ($mode -ne 'Yes' -and $mode -ne 'No') { return }
        $script:deployJob = @{ Entry = $e; Dir = $dir; Mode = $mode }
        $f.Close()
    })
    $f.Controls.Add($ok)

    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = '取消'
    $cancel.SetBounds(536, 372, 96, 32)
    $cancel.DialogResult = 'Cancel'
    $f.Controls.Add($cancel)
    $f.CancelButton = $cancel

    $script:deployJob = $null
    [void](Show-AppDialog $f $ownerForm -CenterInWorkspace)
    if ($script:deployJob) {
        Invoke-DeployArc $script:deployJob.Entry $script:deployJob.Dir $script:deployJob.Mode
        $script:deployJob = $null
    }
}

# ---- 登录态：检查 / 打开专用登录窗口 / 导出 cookie ----
$script:EdgeDebugPort = 9223
$script:EdgeDebugDir = [IO.Path]::GetFullPath((Join-Path $RootDir '..\edge_patch_profile'))
$script:PatchLoginUrls = @(
    'https://115.com/',
    'https://pan.baidu.com/',
    'https://www.anime-sharing.com/login/',
    'https://bbs.kfpromax.com/login.php',
    'https://tieba.baidu.com/',
    'https://2dfan.com/login'
)

function Get-EdgeExe {
    foreach ($c in @('C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
                     'C:\Program Files\Microsoft\Edge\Application\msedge.exe')) {
        if (Test-Path -LiteralPath $c) { return $c }
    }
    $cmd = Get-Command 'msedge' -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function Invoke-PatchPy([string[]]$pyArgs) {
    try { return (script:Invoke-PythonProcess $pyArgs) }
    catch { return $_.Exception.Message }
}

# GGBases 本体（BT / 磁力）检索 —— 保留的「后端入口」。
# 界面上的「GGBases 找本体」按钮以前建好了却从没加进任何容器，是个人人都点不到的死控件，
# 已按决定删除；后端入口（patch_finder.py --gg）原样保留，这里把它包成可复用的函数，
# 资源下载页打开后在后台自动补一次本体检索，命中项照旧追加进同一个列表。
# 返回：CSV 行数组（site/size/date/title/link…），拿不到就返回空数组，绝不抛异常。
function Invoke-GgBasesLookup([string]$kw) {
    if (-not $kw) { return @() }
    $here = $script:RootDir
    if (-not $here) { $here = (Get-Location).Path }
    $pf = Join-Path $here 'patch_finder.py'
    $tsv = Join-Path $here 'ggbases_hits.tsv'
    if (-not (Test-Path -LiteralPath $pf)) { return @() }

    $fp = Get-CacheFingerprint @('gg', $kw)
    $cached = Get-QueryCache $fp
    if ($cached -and (Test-Path -LiteralPath $cached)) {
        try { return @(Import-Csv -LiteralPath $cached -Delimiter "`t" -Encoding UTF8) } catch { return @() }
    }

    $enc = Get-ConsoleEncoding
    $before = $null
    if (Test-Path -LiteralPath $tsv) { $before = (Get-Item -LiteralPath $tsv).LastWriteTimeUtc }
    $out = ''
    try {
        Set-ConsoleUtf8
        $out = [string](Invoke-PatchPy @($pf, '--gg', $kw))
    } catch { $out = '' }
    finally {
        Restore-ConsoleEncoding $enc
    }
    if (-not (Test-Path -LiteralPath $tsv)) { return @() }

    # 后端固定写 ggbases_hits.tsv，换个关键词就会被覆盖。
    # 这里必须双保险，否则会把上一次遗留的结果当成本次结果（读到别的关键词的旧数据）：
    #   ① 后端明说「没搜到」→ 确实无结果；
    #   ② 结果表的时间戳没动 → 后端根本没跑成（加速器没起 / 进程起不来），不能拿旧文件冒充。
    if ($out -match 'GGBases\s*没搜到') { return @() }
    $after = (Get-Item -LiteralPath $tsv).LastWriteTimeUtc
    if ($null -ne $before -and $after -le $before) { return @() }

    # 复制一份带关键词指纹的副本再进缓存，免得缓存命中时读到别的关键词的旧结果。
    try {
        if (-not (Test-Path -LiteralPath $script:QueryCacheDir)) {
            New-Item -ItemType Directory -Path $script:QueryCacheDir -Force | Out-Null
        }
        $copy = Join-Path $script:QueryCacheDir ($fp + '_gg.tsv')
        Copy-Item -LiteralPath $tsv -Destination $copy -Force
        Set-QueryCache $fp $copy
        return @(Import-Csv -LiteralPath $copy -Delimiter "`t" -Encoding UTF8)
    } catch { return @() }
}

function Test-PatchDebugPort {
    try {
        $null = Invoke-WebRequest -Uri "http://127.0.0.1:$script:EdgeDebugPort/json/version" `
            -TimeoutSec 4 -UseBasicParsing
        return $true
    } catch { return $false }
}

function Start-PatchLoginWindow([switch]$Blank, [string]$TargetUrl = '') {
    $edge = Get-EdgeExe
    if (-not $edge) {
        Show-AppMessageBox('找不到 msedge.exe，无法打开登录窗口。', '提示') | Out-Null
        return
    }
    if ($Blank) { $urls = @('about:blank') }
    elseif ($TargetUrl) { $urls = @($TargetUrl) }
    else { $urls = $script:PatchLoginUrls }
    $a = @("--user-data-dir=$script:EdgeDebugDir",
           "--remote-debugging-port=$script:EdgeDebugPort",
           '--no-first-run', '--no-default-browser-check', '--new-window') + $urls
    Start-Process -FilePath $edge -ArgumentList $a
    if (-not $Blank) {
        # 跨页提示走反馈层：不再直接摸全局提示标签（游戏清单页关闭后它可能已失效）
        Set-FbHint $script:gameForm '  专用登录窗口已打开：在里面登录各站，登录完点「导出 cookie」' $true $C_GOLD
    }
}

function Show-PatchLoginState {
    $here = $script:RootDir
    if (-not $here) { $here = (Get-Location).Path }
    $o = Invoke-PatchPy @((Join-Path $here 'patch_finder.py'), '--check')
    $r = Show-AppMessageBox(
        ($o + "`n`n要打开专用登录窗口补登录吗？"), '登录态', 'YesNo', 'Question')
    if ($r -eq 'Yes') { Start-PatchLoginWindow }
}

function Update-PatchCookies {
    $here = $script:RootDir
    if (-not $here) { $here = (Get-Location).Path }
    $dumper = Join-Path $here 'edge_cookie_dump.py'
    if (-not (Test-Path -LiteralPath $dumper)) {
        Show-AppMessageBox("找不到 edge_cookie_dump.py：$dumper", '提示') | Out-Null
        return
    }
    if (-not (Test-PatchDebugPort)) {
        # 窗口被关掉了也能导出：登录态存在 profile 目录里，重开一个空窗口即可
        Start-PatchLoginWindow -Blank
        Start-Sleep -Seconds 7
        if (-not (Test-PatchDebugPort)) {
            Show-AppMessageBox(
                "调试端口 $($script:EdgeDebugPort) 没起来，导出中止。`n先点「打开专用登录窗口」再试。", '提示') | Out-Null
            return
        }
    }
    $o1 = Invoke-PatchPy @($dumper, [string]$script:EdgeDebugPort)
    $o2 = Invoke-PatchPy @((Join-Path $here 'patch_finder.py'), '--check')
    Show-AppMessageBox(($o1 + "`n" + $o2), '导出结果') | Out-Null
}

function Show-PatchProxy {
    $here = $script:RootDir
    if (-not $here) { $here = (Get-Location).Path }
    $o = Invoke-PatchPy @((Join-Path $here 'patch_finder.py'), '--proxy-status')
    Show-AppMessageBox($o, '代理客户端') | Out-Null
}

function Toggle-PatchProxy {
    $here = $script:RootDir
    if (-not $here) { $here = (Get-Location).Path }
    $o = Invoke-PatchPy @((Join-Path $here 'patch_finder.py'), '--proxy-toggle')
    Show-AppMessageBox(($o + "`n`n（关掉后下载 MEGA 等外站资源会直接提示下不了，不会自动拉起客户端）"), '代理自动启停') | Out-Null
}

function Edit-PatchProxy {
    $cfgPath = Join-Path $script:RootDir 'proxy.json'
    $cfg = @{ enabled = $true; exe = ''; args = @(); port = 10810; wait_seconds = 15
              stop_when_done = $true; restore_system_proxy = $true }
    if (Test-Path -LiteralPath $cfgPath) {
        try {
            $j = [IO.File]::ReadAllText($cfgPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
            foreach ($k in @('enabled', 'exe', 'args', 'port', 'wait_seconds', 'stop_when_done', 'restore_system_proxy')) {
                if ($null -ne $j.$k) { $cfg[$k] = $j.$k }
            }
        } catch { }
    }

    $f = New-Object System.Windows.Forms.Form
    $f.Text = '选择加速器'
    $f.ClientSize = New-Object System.Drawing.Size(520, 214)
    $f.StartPosition = 'CenterParent'
    $f.FormBorderStyle = 'FixedDialog'
    $f.MaximizeBox = $false
    $f.MinimizeBox = $false
    $f.BackColor = $C_RAIL
    $f.ForeColor = $C_INK

    $l1 = New-Object System.Windows.Forms.Label
    $l1.Text = '加速器程序（.exe）'
    $l1.SetBounds(18, 14, 200, 20)
    $l1.ForeColor = $C_GREY
    $f.Controls.Add($l1)

    $tbExe = New-Object System.Windows.Forms.TextBox
    $tbExe.Text = [string]$cfg['exe']
    $tbExe.SetBounds(18, 38, 380, 26)
    $tbExe.BackColor = $C_PANEL
    $tbExe.ForeColor = $C_INK
    $tbExe.BorderStyle = 'FixedSingle'
    $f.Controls.Add($tbExe)

    $browse = New-Object System.Windows.Forms.Button
    $browse.Text = '浏览…'
    $browse.SetBounds(406, 37, 96, 28)
    $browse.FlatStyle = 'Flat'
    $browse.BackColor = [System.Drawing.Color]::FromArgb(34, 74, 138)
    $browse.ForeColor = $C_INK
    $browse.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(80, 120, 190)
    $browse.Cursor = 'Hand'
    $browse.Add_Click({
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Title = '选择加速器客户端'
        $dlg.Filter = '可执行文件 (*.exe)|*.exe|全部文件 (*.*)|*.*'
        if ($tbExe.Text) { $dlg.InitialDirectory = Split-Path -Parent $tbExe.Text }
        if ($dlg.ShowDialog() -eq 'OK') { $tbExe.Text = $dlg.FileName }
    })
    $f.Controls.Add($browse)

    $l2 = New-Object System.Windows.Forms.Label
    $l2.Text = '端口（这一项不用管，留空就行）'
    $l2.SetBounds(18, 78, 340, 20)
    $l2.ForeColor = $C_GREY
    $f.Controls.Add($l2)

    $tbPort = New-Object System.Windows.Forms.TextBox
    $tbPort.Text = if ([int]($cfg['port']) -gt 0) { [string]$cfg['port'] } else { '' }
    $tbPort.SetBounds(18, 102, 96, 26)
    $tbPort.BackColor = $C_PANEL
    $tbPort.ForeColor = $C_INK
    $tbPort.BorderStyle = 'FixedSingle'
    $f.Controls.Add($tbPort)

    $tip = New-Object System.Windows.Forms.Label
    $tip.Text = "留空 = 自动：工具会自己在 10810、7890、10809 这些常用端口上找。" +
                [Environment]::NewLine + "只有你的客户端用了冷门端口，才需要把客户端上写的那个数填进来。"
    $tip.SetBounds(126, 100, 380, 40)
    $tip.ForeColor = $C_GREY
    $f.Controls.Add($tip)

    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = '保存'
    $ok.SetBounds(300, 168, 96, 30)
    $ok.FlatStyle = 'Flat'
    $ok.BackColor = [System.Drawing.Color]::FromArgb(30, 108, 70)
    $ok.ForeColor = $C_INK
    $ok.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(70, 160, 110)
    $ok.Cursor = 'Hand'
    $ok.Add_Click({
        $exe = $tbExe.Text.Trim()
        if (-not $exe -or -not (Test-Path -LiteralPath $exe)) {
            Show-AppMessageBox('先选一个存在的 exe。', '选择加速器') | Out-Null
            return
        }
        $portText = $tbPort.Text.Trim()
        $port = 0
        if ($portText) {
            try { $port = [int]$portText } catch { $port = 0 }
            if ($port -lt 1 -or $port -gt 65535) {
                Show-AppMessageBox('端口要么留空，要么填 1–65535 之间的数字。', '选择加速器') | Out-Null
                return
            }
        }
        $new = [ordered]@{
            enabled = [bool]$cfg['enabled']
            exe = $exe
            args = @($cfg['args'])
            port = $port
            wait_seconds = [int]$cfg['wait_seconds']
            stop_when_done = [bool]$cfg['stop_when_done']
            restore_system_proxy = [bool]$cfg['restore_system_proxy']
        }
        try {
            # 手写缩进，跟 Python 侧生成的文件保持同一种样式
            $q = '"'
            $argText = if ($new.args.Count -gt 0) {
                '[' + (($new.args | ForEach-Object { $q + $_ + $q }) -join ', ') + ']'
            } else { '[]' }
            $json = @(
                '{',
                (' "enabled": ' + $new.enabled.ToString().ToLower() + ','),
                (' "exe": ' + $q + ($exe -replace '\\', '\\') + $q + ','),
                (' "args": ' + $argText + ','),
                (' "port": ' + $port + ','),
                (' "wait_seconds": ' + $new.wait_seconds + ','),
                (' "stop_when_done": ' + $new.stop_when_done.ToString().ToLower() + ','),
                (' "restore_system_proxy": ' + $new.restore_system_proxy.ToString().ToLower()),
                '}'
            ) -join "`n"
            $utf8 = New-Object System.Text.UTF8Encoding($false)
            [IO.File]::WriteAllText($cfgPath, $json, $utf8)
            Append-Log ("加速器已更换：{0}  端口 {1}" -f (Split-Path -Leaf $exe), $port)
            $f.Close()
        } catch {
            Show-AppMessageBox('写入 proxy.json 失败：' + $_.Exception.Message, '选择加速器') | Out-Null
        }
    })
    $f.Controls.Add($ok)

    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = '取消'
    $cancel.SetBounds(404, 168, 96, 30)
    $cancel.DialogResult = 'Cancel'
    $cancel.FlatStyle = 'Flat'
    $cancel.BackColor = $C_LINE
    $cancel.ForeColor = $C_INK
    $cancel.FlatAppearance.BorderColor = $C_LINE
    $cancel.Cursor = 'Hand'
    $f.Controls.Add($cancel)
    $f.AcceptButton = $ok
    $f.CancelButton = $cancel

    [void](Show-AppDialog $f -CenterInWorkspace)
}

# 添加网站：只填「检索地址」是必懂的，其余都能留空
function Show-AddSite($ownerForm) {
    $resp = @{ ok = $false; site = $null }
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = '添加网站'
    $dlg.StartPosition = 'CenterParent'
    $dlg.ClientSize = New-Object System.Drawing.Size(560, 286)
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.BackColor = $C_PANEL
    $dlg.ForeColor = $C_INK
    $dlg.Font = New-Object System.Drawing.Font($F_MAIN, 9)
    $dlg.ShowInTaskbar = $false
    $dlg.TopMost = $true

    $mkLbl = {
        param($t, $x, $y, $w)
        $l = New-Object System.Windows.Forms.Label
        $l.SetBounds($x, $y, $w, 20)
        $l.Text = $t
        $l.ForeColor = $C_GREY
        $l.TextAlign = 'MiddleLeft'
        return $l
    }
    $mkBox = {
        param($x, $y, $w)
        $b = New-Object System.Windows.Forms.TextBox
        $b.SetBounds($x, $y, $w, 26)
        $b.BackColor = $C_PANEL_HI
        $b.ForeColor = $C_INK
        $b.BorderStyle = 'FixedSingle'
        return $b
    }

    $lblName = & $mkLbl '站点名' 12 12 76
    $boxName = & $mkBox 92 10 456
    $lblUrl = & $mkLbl '检索地址' 12 50 76
    $boxUrl = & $mkBox 92 48 456
    $hintUrl = New-Object System.Windows.Forms.Label
    $hintUrl.SetBounds(92, 76, 456, 20)
    $hintUrl.Text = '关键词位置写 {q}，例：https://example.com/search?q={q}'
    $hintUrl.ForeColor = $C_GREY

    $chkLogin = New-Object System.Windows.Forms.CheckBox
    $chkLogin.SetBounds(92, 104, 110, 22)
    $chkLogin.Text = '需要登录'
    $chkLogin.FlatStyle = 'Flat'
    $chkLogin.ForeColor = $C_INK
    $chkProxy = New-Object System.Windows.Forms.CheckBox
    $chkProxy.SetBounds(212, 104, 140, 22)
    $chkProxy.Text = '要走加速器'
    $chkProxy.FlatStyle = 'Flat'
    $chkProxy.ForeColor = $C_INK

    $lblCookie = & $mkLbl 'cookie 文件' 12 140 76
    $boxCookie = & $mkBox 92 138 170
    $hintCookie = New-Object System.Windows.Forms.Label
    $hintCookie.SetBounds(92, 162, 170, 16)
    $hintCookie.Text = '留空 = 不读登录态'
    $hintCookie.ForeColor = $C_GREY

    $lblDomain = & $mkLbl '域名' 280 140 44
    $boxDomain = & $mkBox 326 138 220
    $hintDomain = New-Object System.Windows.Forms.Label
    $hintDomain.SetBounds(326, 162, 220, 16)
    $hintDomain.Text = '留空 = 自动按网址识别'
    $hintDomain.ForeColor = $C_GREY

    $lblNote = & $mkLbl '备注' 12 196 76
    $boxNote = & $mkBox 92 194 456

    $btnOk = New-Object System.Windows.Forms.Button
    $btnOk.Text = '添加'
    $btnOk.SetBounds(92, 226, 100, 32)
    $btnOk.FlatStyle = 'Flat'
    $btnOk.FlatAppearance.BorderSize = 1
    $btnOk.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(70, 160, 110)
    $btnOk.BackColor = [System.Drawing.Color]::FromArgb(30, 108, 70)
    $btnOk.ForeColor = $C_INK
    $btnOk.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(46, 136, 94)
    $btnOk.Cursor = 'Hand'

    $btnCancel = New-Object System.Windows.Forms.Button
    $btnCancel.Text = '取消'
    $btnCancel.SetBounds(202, 226, 100, 32)
    $btnCancel.FlatStyle = 'Flat'
    $btnCancel.FlatAppearance.BorderSize = 1
    $btnCancel.FlatAppearance.BorderColor = $C_LINE
    $btnCancel.BackColor = $C_PANEL_HI
    $btnCancel.ForeColor = [System.Drawing.Color]::FromArgb(206, 202, 222)
    $btnCancel.FlatAppearance.MouseOverBackColor = $C_LINE
    $btnCancel.Cursor = 'Hand'

    $btnOk.Add_Click({
        $n = ([string]$boxName.Text).Trim()
        $u = ([string]$boxUrl.Text).Trim()
        if (-not $n) { Show-AppMessageBox($dlg, '站点名不能空。', '提示') | Out-Null; return }
        if (-not $u) { Show-AppMessageBox($dlg, '检索地址不能空。', '提示') | Out-Null; return }
        if ($u -notmatch '\{q\}') {
            Show-AppMessageBox($dlg, "检索地址里要留 {q} 占位。`n例：https://example.com/search?q={q}", '提示') | Out-Null
            return
        }
        $o = [ordered]@{ name = $n; search_url = $u }
        if ($chkLogin.Checked) { $o['need_login'] = $true }
        if ($chkProxy.Checked) { $o['proxy'] = $true }
        if (([string]$boxCookie.Text).Trim()) { $o['cookie_file'] = ([string]$boxCookie.Text).Trim() }
        if (([string]$boxDomain.Text).Trim()) { $o['domain'] = ([string]$boxDomain.Text).Trim().Trim('.') }
        if (([string]$boxNote.Text).Trim()) { $o['note'] = ([string]$boxNote.Text).Trim() }
        $resp.site = $o
        $resp.ok = $true
        $dlg.DialogResult = 'OK'
        $dlg.Close()
    })
    $btnCancel.Add_Click({ $dlg.DialogResult = 'Cancel'; $dlg.Close() })

    foreach ($c in @($lblName, $boxName, $lblUrl, $boxUrl, $hintUrl, $chkLogin, $chkProxy,
                     $lblCookie, $boxCookie, $hintCookie, $lblDomain, $boxDomain, $hintDomain,
                     $lblNote, $boxNote, $btnOk, $btnCancel)) {
        [void]$dlg.Controls.Add($c)
    }
    [void](Show-AppDialog $dlg $ownerForm)
    $dlg.Dispose()
    return $resp
}

# 添加站点订阅：订阅源是一个返回 sites 数组的静态 JSON 网址
function Show-SubscribePrompt($ownerForm) {
    $resp = @{ ok = $false; url = '' }
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = '添加站点订阅'
    $dlg.StartPosition = 'CenterParent'
    $dlg.ClientSize = New-Object System.Drawing.Size(560, 178)
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.BackColor = $C_PANEL
    $dlg.ForeColor = $C_INK
    $dlg.Font = New-Object System.Drawing.Font($F_MAIN, 9)
    $dlg.ShowInTaskbar = $false
    $dlg.TopMost = $true

    $lbl = New-Object System.Windows.Forms.Label
    $lbl.SetBounds(14, 14, 532, 22)
    $lbl.Text = '订阅 JSON 网址（里面是站点数组，或包含 sites 数组的对象）'
    $lbl.ForeColor = $C_GREY

    $box = New-Object System.Windows.Forms.TextBox
    $box.SetBounds(14, 42, 532, 26)
    $box.BackColor = $C_PANEL_HI
    $box.ForeColor = $C_INK
    $box.BorderStyle = 'FixedSingle'

    $hint = New-Object System.Windows.Forms.Label
    $hint.SetBounds(14, 74, 532, 34)
    $hint.Text = '新订阅带来的站点默认不勾选；同名站点会更新网址和备注，但保留本机勾选与 cookie。'
    $hint.ForeColor = $C_GREY

    $btnOk = New-Object System.Windows.Forms.Button
    $btnOk.Text = '订阅并更新'
    $btnOk.SetBounds(344, 126, 100, 32)
    $btnOk.FlatStyle = 'Flat'
    $btnOk.FlatAppearance.BorderSize = 1
    $btnOk.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(70, 160, 110)
    $btnOk.BackColor = [System.Drawing.Color]::FromArgb(30, 108, 70)
    $btnOk.ForeColor = $C_INK
    $btnOk.Cursor = 'Hand'

    $btnCancel = New-Object System.Windows.Forms.Button
    $btnCancel.Text = '取消'
    $btnCancel.SetBounds(450, 126, 96, 32)
    $btnCancel.FlatStyle = 'Flat'
    $btnCancel.FlatAppearance.BorderSize = 1
    $btnCancel.FlatAppearance.BorderColor = $C_LINE
    $btnCancel.BackColor = $C_PANEL_HI
    $btnCancel.ForeColor = [System.Drawing.Color]::FromArgb(206, 202, 222)
    $btnCancel.Cursor = 'Hand'

    $btnOk.Add_Click({
        $u = ([string]$box.Text).Trim()
        if (-not $u -or $u -notmatch '^https?://') {
            Show-AppMessageBox($dlg, '请输入 http(s) 开头的订阅地址。', '提示') | Out-Null
            return
        }
        $resp.url = $u
        $resp.ok = $true
        $dlg.DialogResult = 'OK'
        $dlg.Close()
    })
    $btnCancel.Add_Click({ $dlg.DialogResult = 'Cancel'; $dlg.Close() })
    $dlg.AcceptButton = $btnOk
    $dlg.CancelButton = $btnCancel

    foreach ($c in @($lbl, $box, $hint, $btnOk, $btnCancel)) { [void]$dlg.Controls.Add($c) }
    [void](Show-AppDialog $dlg $ownerForm)
    $dlg.Dispose()
    return $resp
}

# Python 后端不可用时，把 sites.json 直接映射成网站清单表格行。
function ConvertFrom-LocalSitesJson([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return @() }
    try {
        $jsonSites = @(Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json)
        return @(foreach ($s in $jsonSites) {
            $secVal = 0.0
            if ($null -ne $s.sec) { [void][double]::TryParse([string]$s.sec, [ref]$secVal) }
            [pscustomobject]@{
                on     = if ($null -eq $s.on -or [bool]$s.on) { '1' } else { '0' }
                name   = [string]$s.name
                login  = if ([bool]$s.need_login) { '1' } else { '0' }
                proxy  = if ([bool]$s.proxy) { '1' } else { '0' }
                sec    = [string]$secVal
                est    = [string]$secVal
                url    = [string]$s.search_url
                note   = [string]$s.note
                cookie = [string]$s.cookie_file
            }
        })
    } catch {
        return @()
    }
}

# 网站清单：补丁搜索会去哪些站搜。sites.json 是唯一数据源，加完立刻生效
function Show-Sites($ownerForm = $null, [string]$shotPath = '', $EmbedIn = $null) {
    # $EmbedIn 保留只为兼容旧调用点（主窗口传的是工作区面板）；
    # 内嵌与否现在统一看「主窗口右侧工作区可见」，不再看这个参数。
    $here = $script:RootDir
    if (-not $here) { $here = (Get-Location).Path }
    $finder = Join-Path $here 'patch_finder.py'
    $tsv = Join-Path $here 'sites_list.tsv'
    $sitesJson = Join-Path $here 'sites.json'

    # 上一次留下的网站清单页先关掉：它的 FormClosed 会清空 $script:SitesCtx，
    # 不先关就开会互相覆盖上下文（先关旧的，再建新的）。
    if ($null -ne $script:siteEmbedForm -and -not $script:siteEmbedForm.IsDisposed) {
        try { $script:siteEmbedForm.Close() } catch { }
    }

    # 页面要挂到主窗口右侧工作区（Show-AppPage，modeless），Show-Sites 一返回，
    # 这里的函数局部变量就没了，事件处理器再按名字取 $lv / $reload 只会拿到 $null。
    # 所以跨事件要用的东西统一收进 $script:SitesCtx，处理器和脚本块一律从 ctx 取别名。
    # 这里刻意不加 GetNewClosure：闭包会切断脚本级函数按名调用，
    # Invoke-PatchPy / Show-AppMessageBox / Draw-Crystal 这些就调不到了。
    $script:SitesCtx = @{
        here = $here; finder = $finder; tsv = $tsv; sitesJson = $sitesJson
        f = $null; lv = $null; tip = $null
        btnAdd = $null; btnImportSites = $null; btnExportSites = $null
        btnSub = $null; btnSubUpdate = $null; btnAll = $null; btnNone = $null; btnClose = $null
        est = $null; updTip = $null; renderRows = $null; reload = $null
        actExportSites = $null; actImportSites = $null; actSubAdd = $null; actSubUpdate = $null
        actDel = $null; actOpen = $null; actTest = $null; actLogin = $null; actSync = $null
        actImport = $null; actExport = $null
        setAllSites = $null; saveOn = $null; saveOnAsync = $null; loadOnce = $null
        initialLoaded = $false; shotPath = $shotPath
    }

    # 内嵌判定统一走「主窗口右侧工作区可见」这一条，跟找游戏 / 资源下载 / 补丁搜索 / 译文对照页一致。
    # 以前这里看的是 $EmbedIn 传没传，导致内嵌时走 ShowDialog 模态：弹出的 owned 面板会被立刻
    # deactivate（展开态截不到），主窗口还会残留禁用，只能靠 EnableWindow 兜底。
    $embedInWorkspace = $null -ne $script:MainWorkspace -and
        -not $script:MainWorkspace.IsDisposed -and $script:MainWorkspace.Visible
    $f = New-Object System.Windows.Forms.Form
    if (-not $embedInWorkspace) {
        $f.Text = '网站清单 · 补丁搜索会去哪些站搜'
        $f.StartPosition = 'CenterParent'
        $f.Size = New-Object System.Drawing.Size(860, 480)
        $f.MinimumSize = New-Object System.Drawing.Size(840, 420)
    }
    $f.BackColor = $C_PANEL
    $f.ForeColor = $C_INK
    $f.Font = New-Object System.Drawing.Font($F_MAIN, 9)
    $script:SitesCtx.f = $f

    $tip = New-Object System.Windows.Forms.Label
    $tip.Dock = 'Top'
    $tip.Height = 62
    $tip.ForeColor = $C_GREY
    $tip.TextAlign = 'MiddleLeft'
    $tip.Text = '  这里管的是「搜补丁」会去哪些站。勾掉的站不再参与搜索，能直接省时间。'
    $script:SitesCtx.tip = $tip
    $tip.add_Paint({
        param($s, $e)
        $tip = $script:SitesCtx.tip
        if ($script:Theme -ne '东方') {
            $sc = $script:SC; $yy = $tip.Height / 2; $xs = $tip.Width - 92
            for ($k = 0; $k -lt 4; $k++) {
                Draw-Crystal $e.Graphics ($xs + $k * 16 * $sc) $yy (3.2 * $sc) $script:FlanCrystals[$k]
            }
        }
    })

    $lv = New-Object System.Windows.Forms.ListView
    $script:SitesCtx.lv = $lv
    $lv.Dock = 'Fill'
    $lv.View = 'Details'
    $lv.CheckBoxes = $true
    $lv.FullRowSelect = $true
    $lv.MultiSelect = $false
    $lv.HideSelection = $false
    $lv.BackColor = $C_LOG
    $lv.ForeColor = [System.Drawing.Color]::FromArgb(206, 202, 222)
    $lv.BorderStyle = 'None'
    $lv.ShowItemToolTips = $true
    # 「需登录」「加速器」两列原来只有 54px，列头三个字放不下会被压扁；
    # 从「检索地址」匀 20px 过来，总宽不变。
    foreach ($cc in @(@('站点', 152), @('耗时', 62), @('需登录', 64), @('加速器', 64), @('检索地址', 276), @('备注', 182))) {
        [void]$lv.Columns.Add($cc[0], [int]$cc[1])
    }

    $bottom = New-Object System.Windows.Forms.Panel
    $bottom.Dock = 'Bottom'
    $bottom.Height = 50
    $bottom.BackColor = $C_PANEL

    $mkBtn = {
        param($t, $x, $w, $r, $g, $b, [string]$gemTag = "")
        $btn = New-Object System.Windows.Forms.Button
        $btn.Text = $t
        $btn.SetBounds($x, 9, $w, 32)
        $btn.FlatStyle = 'Flat'
        $btn.FlatAppearance.BorderSize = 1
        $btn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb([Math]::Min(255, $r + 70), [Math]::Min(255, $g + 70), [Math]::Min(255, $b + 70))
        $btn.BackColor = [System.Drawing.Color]::FromArgb($r, $g, $b)
        $btn.ForeColor = $C_INK
        $btn.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb([Math]::Min(255, $r + 28), [Math]::Min(255, $g + 28), [Math]::Min(255, $b + 28))
        $btn.Cursor = 'Hand'
        if ($gemTag) {
            # 宝石标记挂到控件 Tag 上：画笔事件是 Show-Sites 返回之后才触发的普通事件处理器，
            # 直接读 $gemTag（mkBtn 的局部变量）会拿到 $null。
            $btn.Tag = $gemTag
            $btn.add_Paint({
                param($bs, $be)
                if ($script:Theme -ne '东方') {
                    Draw-Crystal $be.Graphics ($bs.Width - 11) 11 3.0 (Get-GemColor $bs.Tag)
                }
            })
        }
        return $btn
    }

    $btnAdd = & $mkBtn '添加网站' 10 112 30 108 70 'output'
    $btnImportSites = & $mkBtn '导入站点' 130 104 34 74 138 ''
    $btnExportSites = & $mkBtn '导出站点' 242 104 42 92 70 ''
    $btnSub = & $mkBtn '添加订阅' 354 112 74 56 116 ''
    $btnSubUpdate = & $mkBtn '更新订阅' 474 104 70 70 100 ''
    $btnAll = & $mkBtn '全选' 586 58 62 62 74 'clean'
    $btnNone = & $mkBtn '全不选' 650 84 62 62 74 'clean'
    $btnClose = & $mkBtn '关闭' 740 100 58 58 68 ''
    $script:SitesCtx.btnAdd = $btnAdd
    $script:SitesCtx.btnImportSites = $btnImportSites
    $script:SitesCtx.btnExportSites = $btnExportSites
    $script:SitesCtx.btnSub = $btnSub
    $script:SitesCtx.btnSubUpdate = $btnSubUpdate
    $script:SitesCtx.btnAll = $btnAll
    $script:SitesCtx.btnNone = $btnNone
    $script:SitesCtx.btnClose = $btnClose

    $script:SitesLoading = $false
    $script:SitesReloading = $false
    $script:SitesFallback = $false
    $script:SitesDirty = $false

    # 总计：2DFan+贴吧（timing.json 实测）+ 每个勾选站的耗时（实测值优先，没有就用后端估的 est）
    $est = {
        $lv = $script:SitesCtx.lv
        $here = $script:SitesCtx.here
        $fx = 14.0
        $tp = Join-Path $here 'timing.json'
        if (Test-Path -LiteralPath $tp) {
            try {
                $tj = Get-Content -LiteralPath $tp -Raw -Encoding UTF8 | ConvertFrom-Json
                if ($null -ne $tj.dfan) { $fx = [double]$tj.dfan + [double]$tj.tieba }
            } catch { }
        }
        $sum = 0.0
        $n = 0
        $estFlag = $false
        foreach ($it in $lv.Items) {
            if (-not $it.Checked) { continue }
            $n++
            $secTxt = [string]$it.Tag.sec
            $d = 0.0
            if ($secTxt -and [double]::TryParse($secTxt, [ref]$d)) {
                $sum += $d
            } else {
                $sum += [double]$it.Tag.est
                $estFlag = $true
            }
        }
        @{ n = $n; fx = [Math]::Round($fx, 0); sites = [Math]::Round($sum, 0)
           total = [Math]::Round($fx + $sum, 0); approx = $estFlag }
    }

    $updTip = {
        $est = $script:SitesCtx.est
        $tip = $script:SitesCtx.tip
        $lv = $script:SitesCtx.lv
        $btnAll = $script:SitesCtx.btnAll
        $btnNone = $script:SitesCtx.btnNone
        $e = & $est
        $tail = ''
        if ($e.approx) { $tail = '（含未跑过的站，按性质粗估）' }
        $srcTag = ''
        if ($script:SitesFallback) { $srcTag = '；后端未刷新，当前为 sites.json 本地兜底' }
        $tip.Text = ("  共 {0} 个站，已勾选 {1} 个 —— 预计一次补丁搜索 ≈ {2} 秒{3}{4}`r`n" +
                     "  其中 2DFan+贴吧 固定 {5}s，勾选站 {6}s；底部可导入/导出/订阅，右键可登录、试搜或删除。") -f `
            $lv.Items.Count, $e.n, $e.total, $tail, $srcTag, $e.fx, $e.sites
        try {
            $btnAll.Enabled = ($e.n -lt $lv.Items.Count)
            $btnNone.Enabled = ($e.n -gt 0)
        } catch { }
    }

    $renderRows = {
        param([object[]]$rows)
        $lv = $script:SitesCtx.lv
        $updTip = $script:SitesCtx.updTip
        $script:SitesLoading = $true
        $lv.BeginUpdate()
        try {
            $lv.Items.Clear()
            foreach ($r in $rows) {
                $it = New-Object System.Windows.Forms.ListViewItem([string]$r.name)
                $secTxt = [string]$r.sec
                if ($secTxt) {
                    [void]$it.SubItems.Add($secTxt + 's')
                } else {
                    [void]$it.SubItems.Add('~' + [string]$r.est + 's')
                }
                [void]$it.SubItems.Add($(if ([string]$r.login -eq '1') { '要' } else { '不要' }))
                [void]$it.SubItems.Add($(if ([string]$r.proxy -eq '1') { '走' } else { '直连' }))
                [void]$it.SubItems.Add([string]$r.url)
                [void]$it.SubItems.Add([string]$r.note)
                $it.Tag = $r
                $it.Checked = ([string]$r.on -ne '0')
                $it.ToolTipText = ([string]$r.url) + $(if ([string]$r.note) { "`r`n" + [string]$r.note } else { '' })
                [void]$lv.Items.Add($it)
            }
        } finally {
            $lv.EndUpdate()
            $script:SitesLoading = $false
        }
        & $updTip
        $script:SitesDirty = $false
    }

    $reload = {
        param([switch]$NoBackend)
        $tsv = $script:SitesCtx.tsv
        $sitesJson = $script:SitesCtx.sitesJson
        $finder = $script:SitesCtx.finder
        $lv = $script:SitesCtx.lv
        $tip = $script:SitesCtx.tip
        $renderRows = $script:SitesCtx.renderRows
        $updTip = $script:SitesCtx.updTip
        # Invoke-PatchPy 等待期间会泵消息，防止 Shown/按钮重入把同一份 TSV 边读边删。
        if ($script:SitesReloading) { return }
        $script:SitesReloading = $true
        try {
            # 先用上次 TSV 或 sites.json 秒开列表。首次 Shown 不自动跑 Python：
            # 嵌套消息循环里关窗会出现 FormClosing 后模态不退出、主窗口仍禁用的假死。
            $cachedRows = @()
            if (Test-Path -LiteralPath $tsv) {
                $cachedRows = @(Import-Csv -LiteralPath $tsv -Delimiter "`t" -Encoding UTF8)
            }
            if ($cachedRows.Count -gt 0) {
                $script:SitesFallback = $false
                & $renderRows $cachedRows
            } elseif ($lv.Items.Count -eq 0) {
                $localRows = @(ConvertFrom-LocalSitesJson $sitesJson)
                if ($localRows.Count -gt 0) {
                    $script:SitesFallback = $true
                    & $renderRows $localRows
                }
            }

            if ($NoBackend) { return }

            $raw = Invoke-PatchPy @($finder, '--sites')
            $rows = @()
            if (Test-Path -LiteralPath $tsv) {
                $rows = @(Import-Csv -LiteralPath $tsv -Delimiter "`t" -Encoding UTF8)
            }

            # Python/TSV 偶发启动失败时，直接用 sites.json 兜底，避免刷新后清空已显示的缓存。
            if ($rows.Count -eq 0) {
                $jsonRows = @(ConvertFrom-LocalSitesJson $sitesJson)
                if ($jsonRows.Count -gt 0) {
                    $rows = $jsonRows
                    $script:SitesFallback = $true
                }
            } else {
                $script:SitesFallback = $false
            }

            # 后端偶发超时时不要先清空旧列表；保留当前行，避免界面看起来像“网站全没了”。
            if ($rows.Count -eq 0) {
                if ($lv.Items.Count -eq 0) {
                    $why = ($raw.Trim() -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last 1)
                    if (-not $why) { $why = '站点清单为空或后端未返回数据' }
                    $tip.Text = '  暂时没读到站点：' + $why + '（sites.json 不会被删除，可关闭后重新打开）'
                } else {
                    & $updTip
                }
                return
            }

            & $renderRows $rows
        } finally {
            $script:SitesReloading = $false
        }
    }

    $btnAdd.Add_Click({
        $f = $script:SitesCtx.f
        $here = $script:SitesCtx.here
        $finder = $script:SitesCtx.finder
        $reload = $script:SitesCtx.reload
        $r = Show-AddSite $f
        if (-not $r.ok) { return }
        $tmp = Join-Path $here '输出\_new_site.json'
        try {
            $json = ($r.site | ConvertTo-Json -Compress)
            [IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
        } catch {
            Show-AppMessageBox($f, '写临时文件失败：' + $_.Exception.Message, '提示') | Out-Null
            return
        }
        $out = Invoke-PatchPy @($finder, '--add-site-file', $tmp)
        Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue
        & $reload
        if ($out -match '已添加') {
            Show-AppMessageBox($f, $out.Trim(), '已添加') | Out-Null
        } else {
            Show-AppMessageBox($f, $out.Trim(), '没加进去') | Out-Null
        }
    })

    $actExportSites = {
        $f = $script:SitesCtx.f
        $finder = $script:SitesCtx.finder
        $sfd = New-Object System.Windows.Forms.SaveFileDialog
        $sfd.Title = '导出站点清单'
        $sfd.Filter = 'JSON 站点清单 (*.json)|*.json'
        $sfd.FileName = ('sites分享_{0}.json' -f (Get-Date -Format 'yyyyMMdd'))
        if ($sfd.ShowDialog($f) -ne 'OK') { return }

        $out = Invoke-PatchPy @($finder, '--export-sites', $sfd.FileName)
        if ($out -match '已导出') {
            Show-AppMessageBox($f, $out.Trim(), '导出站点') | Out-Null
        } else {
            Show-AppMessageBox($f, $out.Trim(), '导出失败') | Out-Null
        }
    }

    $actImportSites = {
        $f = $script:SitesCtx.f
        $finder = $script:SitesCtx.finder
        $reload = $script:SitesCtx.reload
        $tip = $script:SitesCtx.tip
        $ofd = New-Object System.Windows.Forms.OpenFileDialog
        $ofd.Title = '选择要导入的站点 JSON'
        $ofd.Filter = 'JSON 站点清单 (*.json)|*.json|所有文件 (*.*)|*.*'
        if ($ofd.ShowDialog($f) -ne 'OK') { return }

        $overwriteAns = Show-AppMessageBox(
            $f,
            "遇到同名站点时怎么处理？`n`n是 = 用文件内容更新网址、登录要求和备注（保留本机勾选/cookie）`n否 = 保留本机同名站，只加入新站`n取消 = 中止导入",
            '同名站点处理',
            [System.Windows.Forms.MessageBoxButtons]::YesNoCancel,
            [System.Windows.Forms.MessageBoxIcon]::Question)
        if ($overwriteAns -eq 'Cancel') { return }

        $enableAns = Show-AppMessageBox(
            $f,
            "是否立即勾选本次新增的站点？`n`n建议选「否」：先核对网址，再手动启用，避免陌生站点拖慢搜索。",
            '新增站点启用方式',
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question)

        $mode = if ($overwriteAns -eq 'Yes') { 'overwrite' } else { 'skip' }
        $pyArgs = @($finder, '--import-sites', $ofd.FileName, '--import-mode', $mode)
        if ($enableAns -eq 'Yes') { $pyArgs += '--enable-new' }

        $f.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
        $tip.Text = '  正在导入站点…'
        [Scarlet.ScarletPump]::Drain()
        try {
            $out = Invoke-PatchPy $pyArgs
        } finally {
            $f.Cursor = [System.Windows.Forms.Cursors]::Default
        }
        & $reload
        Show-AppMessageBox($f, $out.Trim(), '导入站点') | Out-Null
    }

    $actSubAdd = {
        $f = $script:SitesCtx.f
        $finder = $script:SitesCtx.finder
        $reload = $script:SitesCtx.reload
        $tip = $script:SitesCtx.tip
        $r = Show-SubscribePrompt $f
        if (-not $r.ok) { return }

        $enc0 = Get-ConsoleEncoding
        $f.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
        $tip.Text = '  正在拉取并更新订阅源…'
        [Scarlet.ScarletPump]::Drain()
        try {
            Set-ConsoleUtf8
            $out = Invoke-PatchPy @($finder, '--add-subscription', $r.url)
        } finally {
            Restore-ConsoleEncoding $enc0
            $f.Cursor = [System.Windows.Forms.Cursors]::Default
        }
        & $reload
        Show-AppMessageBox($f, $out.Trim(), '站点订阅') | Out-Null
    }

    $actSubUpdate = {
        $f = $script:SitesCtx.f
        $finder = $script:SitesCtx.finder
        $reload = $script:SitesCtx.reload
        $tip = $script:SitesCtx.tip
        $enc0 = Get-ConsoleEncoding
        $f.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
        $tip.Text = '  正在更新全部订阅源…'
        [Scarlet.ScarletPump]::Drain()
        try {
            Set-ConsoleUtf8
            $out = Invoke-PatchPy @($finder, '--update-subscriptions')
        } finally {
            Restore-ConsoleEncoding $enc0
            $f.Cursor = [System.Windows.Forms.Cursors]::Default
        }
        & $reload
        Show-AppMessageBox($f, $out.Trim(), '更新订阅') | Out-Null
    }

    $btnExportSites.Add_Click({ & $script:SitesCtx.actExportSites })
    $btnImportSites.Add_Click({ & $script:SitesCtx.actImportSites })
    $btnSub.Add_Click({ & $script:SitesCtx.actSubAdd })
    $btnSubUpdate.Add_Click({ & $script:SitesCtx.actSubUpdate })

    # —— 行操作动作（底部不放按钮，统一进右键菜单）——
    $actDel = {
        $f = $script:SitesCtx.f
        $lv = $script:SitesCtx.lv
        $finder = $script:SitesCtx.finder
        $reload = $script:SitesCtx.reload
        if ($lv.SelectedItems.Count -eq 0) {
            Show-AppMessageBox($f, '先在列表里选一行。', '提示') | Out-Null
            return
        }
        $nm = [string]$lv.SelectedItems[0].Text
        $yes = Show-AppMessageBox($f, "从清单里删掉「$nm」？`n（只是不再用它搜补丁，cookie 文件不动）", '确认',
            [System.Windows.Forms.MessageBoxButtons]::YesNo)
        if ($yes -ne 'Yes') { return }
        $out = Invoke-PatchPy @($finder, '--del-site', $nm)
        & $reload
        if ($out -notmatch '已删除') {
            Show-AppMessageBox($f, $out.Trim(), '没删掉') | Out-Null
        }
    }

    $actOpen = {
        $lv = $script:SitesCtx.lv
        if ($lv.SelectedItems.Count -eq 0) {
            Show-AppMessageBox($f, '先在列表里选一行。', '提示') | Out-Null
            return
        }
        $u = [string]$lv.SelectedItems[0].Tag.url
        try {
            $uri = [Uri]$u
            Start-Process ($uri.Scheme + '://' + $uri.Host + '/')
        } catch { Start-Process $u }
    }

    $actTest = {
        $f = $script:SitesCtx.f
        $lv = $script:SitesCtx.lv
        $finder = $script:SitesCtx.finder
        $tip = $script:SitesCtx.tip
        $reload = $script:SitesCtx.reload
        if ($lv.SelectedItems.Count -eq 0) {
            Show-AppMessageBox($f, '先在列表里选一行。', '提示') | Out-Null
            return
        }
        $nm = [string]$lv.SelectedItems[0].Text
        $tip.Text = "  正在试搜「$nm」…（拿「おさこい」当样本关键词）"
        [Scarlet.ScarletPump]::Drain()
        $enc0 = Get-ConsoleEncoding
        try {
            Set-ConsoleUtf8
            $out = Invoke-PatchPy @($finder, '--test-site', $nm, 'おさこい')
        } finally {
            Restore-ConsoleEncoding $enc0
        }
        if ($out.Length -gt 1200) { $out = $out.Substring(0, 1200) + "`n…" }
        Show-AppMessageBox($f, $out.Trim(), '试搜结果') | Out-Null
        & $reload
    }

    $actLogin = {
        $lv = $script:SitesCtx.lv
        $f = $script:SitesCtx.f
        $target = ''
        if ($lv.SelectedItems.Count -gt 0) {
            $u = [string]$lv.SelectedItems[0].Tag.url
            try { $uri = [Uri]$u; $target = $uri.Scheme + '://' + $uri.Host + '/' } catch {}
        }
        Start-PatchLoginWindow -TargetUrl $target
    }

    $actSync = { Update-PatchCookies }

    $actImport = {
        $f = $script:SitesCtx.f
        $lv = $script:SitesCtx.lv
        $finder = $script:SitesCtx.finder
        $here = $script:SitesCtx.here
        if ($lv.SelectedItems.Count -eq 0) {
            Show-AppMessageBox($f, '先在列表里选一行。', '提示') | Out-Null
            return
        }
        $sel = $lv.SelectedItems[0]
        $siteName = [string]$sel.Text
        $cf = [string]$sel.Tag.cookie
        if (-not $cf) {
            Show-AppMessageBox($f, '该站没登记 cookie 文件名，先在「添加网站」里填 cookie 文件。', '提示') | Out-Null
            return
        }

        $dlg = New-Object System.Windows.Forms.Form
        $dlg.Text = "导入 cookie · $siteName"
        $dlg.StartPosition = 'CenterParent'
        $dlg.ClientSize = New-Object System.Drawing.Size(560, 380)
        $dlg.FormBorderStyle = 'FixedDialog'
        $dlg.MaximizeBox = $false
        $dlg.MinimizeBox = $false
        $dlg.BackColor = $C_PANEL
        $dlg.ForeColor = $C_INK
        $dlg.Font = New-Object System.Drawing.Font($F_MAIN, 9)
        $dlg.ShowInTaskbar = $false
        $dlg.TopMost = $true

        $hint = New-Object System.Windows.Forms.Label
        $hint.SetBounds(14, 10, 532, 34)
        $hint.ForeColor = $C_GREY
        $hint.Text = '支持 JSON 数组或 Netscape cookie.txt；可以直接粘贴文本，也可以选本地文件。'

        $rbPaste = New-Object System.Windows.Forms.RadioButton
        $rbPaste.SetBounds(14, 48, 120, 22)
        $rbPaste.Text = '粘贴文本导入'
        $rbPaste.Checked = $true
        $rbPaste.ForeColor = $C_INK
        $rbPaste.FlatStyle = 'Flat'

        $rbFile = New-Object System.Windows.Forms.RadioButton
        $rbFile.SetBounds(150, 48, 120, 22)
        $rbFile.Text = '从文件导入'
        $rbFile.ForeColor = $C_INK
        $rbFile.FlatStyle = 'Flat'

        $txtPaste = New-Object System.Windows.Forms.TextBox
        $txtPaste.SetBounds(14, 78, 532, 190)
        $txtPaste.Multiline = $true
        $txtPaste.ScrollBars = 'Vertical'
        $txtPaste.BackColor = $C_PANEL_HI
        $txtPaste.ForeColor = $C_INK
        $txtPaste.BorderStyle = 'FixedSingle'

        $boxFile = New-Object System.Windows.Forms.TextBox
        $boxFile.SetBounds(14, 280, 420, 26)
        $boxFile.BackColor = $C_PANEL_HI
        $boxFile.ForeColor = $C_INK
        $boxFile.BorderStyle = 'FixedSingle'
        $boxFile.Enabled = $false

        $btnBrowse = New-Object System.Windows.Forms.Button
        $btnBrowse.Text = '浏览…'
        $btnBrowse.SetBounds(444, 279, 102, 28)
        $btnBrowse.FlatStyle = 'Flat'
        $btnBrowse.FlatAppearance.BorderSize = 1
        $btnBrowse.FlatAppearance.BorderColor = $C_LINE
        $btnBrowse.BackColor = $C_PANEL_HI
        $btnBrowse.ForeColor = [System.Drawing.Color]::FromArgb(206, 202, 222)
        $btnBrowse.Cursor = 'Hand'
        $btnBrowse.Enabled = $false

        $syncMode = {
            $txtPaste.Enabled = $rbPaste.Checked
            $boxFile.Enabled = $rbFile.Checked
            $btnBrowse.Enabled = $rbFile.Checked
        }
        $rbPaste.Add_CheckedChanged({ & $syncMode })
        $rbFile.Add_CheckedChanged({ & $syncMode })

        $btnBrowse.Add_Click({
            $ofd = New-Object System.Windows.Forms.OpenFileDialog
            $ofd.Title = '选择要导入的 cookie 文件'
            $ofd.Filter = 'Cookie 文件 (*.json;*.txt;*.cookie)|*.json;*.txt;*.cookie|所有文件 (*.*)|*.*'
            if ($ofd.ShowDialog() -eq 'OK') { $boxFile.Text = $ofd.FileName }
        })

        $btnOk = New-Object System.Windows.Forms.Button
        $btnOk.Text = '导入'
        $btnOk.SetBounds(350, 330, 90, 32)
        $btnOk.FlatStyle = 'Flat'
        $btnOk.FlatAppearance.BorderSize = 1
        $btnOk.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(70, 160, 110)
        $btnOk.BackColor = [System.Drawing.Color]::FromArgb(30, 108, 70)
        $btnOk.ForeColor = $C_INK
        $btnOk.Cursor = 'Hand'

        $btnCancel = New-Object System.Windows.Forms.Button
        $btnCancel.Text = '取消'
        $btnCancel.SetBounds(452, 330, 90, 32)
        $btnCancel.FlatStyle = 'Flat'
        $btnCancel.FlatAppearance.BorderSize = 1
        $btnCancel.FlatAppearance.BorderColor = $C_LINE
        $btnCancel.BackColor = $C_PANEL_HI
        $btnCancel.ForeColor = [System.Drawing.Color]::FromArgb(206, 202, 222)
        $btnCancel.Cursor = 'Hand'

        $importFromFile = {
            param([string]$srcFile)
            $out = Invoke-PatchPy @($finder, '--import-cookie', $siteName, $srcFile)
            $existsLine = ($out -split "`r?`n" | Where-Object { $_ -match '^EXISTS:' } | Select-Object -First 1)
            if ($existsLine) {
                $msg = $existsLine -replace '^EXISTS:\s*', ''
                $ans = Show-AppMessageBox($dlg, $msg + "`n确定覆盖现有 cookie 吗？", '已有 cookie 文件', 'YesNo', 'Question')
                if ($ans -ne 'Yes') { return }
                $out = Invoke-PatchPy @($finder, '--import-cookie', $siteName, $srcFile, '--overwrite')
            }
            Show-AppMessageBox($dlg, $out.Trim(), '导入 cookie') | Out-Null
        }

        $btnOk.Add_Click({
            $tmp = $null
            try {
                if ($rbFile.Checked) {
                    $srcFile = ([string]$boxFile.Text).Trim()
                    if (-not $srcFile) { Show-AppMessageBox($dlg, '先选一个 cookie 文件。', '提示') | Out-Null; return }
                } else {
                    $txt = $txtPaste.Text
                    if (-not $txt.Trim()) { Show-AppMessageBox($dlg, '先粘贴 cookie 文本。', '提示') | Out-Null; return }
                    $tmpDir = Join-Path $here '输出'
                    if (-not (Test-Path $tmpDir)) { New-Item -ItemType Directory -Path $tmpDir | Out-Null }
                    $tmp = Join-Path $tmpDir '_import_cookie.txt'
                    [IO.File]::WriteAllText($tmp, $txt, (New-Object System.Text.UTF8Encoding($false)))
                    $srcFile = $tmp
                }
                & $importFromFile $srcFile
                $dlg.DialogResult = 'OK'
                $dlg.Close()
            } finally {
                if ($tmp) { Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue }
            }
        })
        $btnCancel.Add_Click({ $dlg.DialogResult = 'Cancel'; $dlg.Close() })

        foreach ($c in @($hint, $rbPaste, $rbFile, $txtPaste, $boxFile, $btnBrowse, $btnOk, $btnCancel)) {
            [void]$dlg.Controls.Add($c)
        }
        [void](Show-AppDialog $dlg $f)
        $dlg.Dispose()
    }

    $actExport = {
        $f = $script:SitesCtx.f
        $lv = $script:SitesCtx.lv
        $finder = $script:SitesCtx.finder
        if ($lv.SelectedItems.Count -eq 0) {
            Show-AppMessageBox($f, '先在列表里选一行。', '提示') | Out-Null
            return
        }
        $sel = $lv.SelectedItems[0]
        $siteName = [string]$sel.Text
        $cf = [string]$sel.Tag.cookie
        if (-not $cf) {
            Show-AppMessageBox($f, '该站没登记 cookie 文件名。', '提示') | Out-Null
            return
        }

        $dlg = New-Object System.Windows.Forms.Form
        $dlg.Text = "导出 cookie · $siteName"
        $dlg.StartPosition = 'CenterParent'
        $dlg.ClientSize = New-Object System.Drawing.Size(480, 230)
        $dlg.FormBorderStyle = 'FixedDialog'
        $dlg.MaximizeBox = $false
        $dlg.MinimizeBox = $false
        $dlg.BackColor = $C_PANEL
        $dlg.ForeColor = $C_INK
        $dlg.Font = New-Object System.Drawing.Font($F_MAIN, 9)
        $dlg.ShowInTaskbar = $false
        $dlg.TopMost = $true

        $hint = New-Object System.Windows.Forms.Label
        $hint.SetBounds(14, 12, 452, 34)
        $hint.ForeColor = $C_GREY
        $hint.Text = '把本机已保存的该站 cookie 备份出去；JSON 便于程序回读，Netscape txt 便于搬到别的软件。'

        $rbJson = New-Object System.Windows.Forms.RadioButton
        $rbJson.SetBounds(14, 56, 160, 22)
        $rbJson.Text = 'JSON 格式'
        $rbJson.Checked = $true
        $rbJson.ForeColor = $C_INK
        $rbJson.FlatStyle = 'Flat'

        $rbNs = New-Object System.Windows.Forms.RadioButton
        $rbNs.SetBounds(180, 56, 180, 22)
        $rbNs.Text = 'Netscape cookie.txt'
        $rbNs.ForeColor = $C_INK
        $rbNs.FlatStyle = 'Flat'

        $getFmt = { if ($rbNs.Checked) { 'netscape' } else { 'json' } }

        $btnCopy = New-Object System.Windows.Forms.Button
        $btnCopy.Text = '复制到剪贴板'
        $btnCopy.SetBounds(14, 104, 210, 34)
        $btnCopy.FlatStyle = 'Flat'
        $btnCopy.FlatAppearance.BorderSize = 1
        $btnCopy.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(70, 160, 110)
        $btnCopy.BackColor = [System.Drawing.Color]::FromArgb(30, 108, 70)
        $btnCopy.ForeColor = $C_INK
        $btnCopy.Cursor = 'Hand'

        $btnSave = New-Object System.Windows.Forms.Button
        $btnSave.Text = '保存到文件…'
        $btnSave.SetBounds(240, 104, 210, 34)
        $btnSave.FlatStyle = 'Flat'
        $btnSave.FlatAppearance.BorderSize = 1
        $btnSave.FlatAppearance.BorderColor = $C_LINE
        $btnSave.BackColor = $C_PANEL_HI
        $btnSave.ForeColor = [System.Drawing.Color]::FromArgb(206, 202, 222)
        $btnSave.Cursor = 'Hand'

        $btnClose = New-Object System.Windows.Forms.Button
        $btnClose.Text = '关闭'
        $btnClose.SetBounds(240, 156, 210, 30)
        $btnClose.FlatStyle = 'Flat'
        $btnClose.FlatAppearance.BorderSize = 1
        $btnClose.FlatAppearance.BorderColor = $C_LINE
        $btnClose.BackColor = $C_PANEL_HI
        $btnClose.ForeColor = [System.Drawing.Color]::FromArgb(206, 202, 222)
        $btnClose.Cursor = 'Hand'

        $btnCopy.Add_Click({
            $fmt = & $getFmt
            $out = Invoke-PatchPy @($finder, '--export-cookie', $siteName, '--format', $fmt)
            $first = ($out -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1)
            if ($first -match '^(错误|导出失败)') {
                Show-AppMessageBox($dlg, $out.Trim(), '导出失败') | Out-Null
                return
            }
            [System.Windows.Forms.Clipboard]::SetText($out.TrimEnd())
            Show-AppMessageBox($dlg, "已复制到剪贴板（$fmt 格式）。", '导出 cookie') | Out-Null
        })

        $btnSave.Add_Click({
            $fmt = & $getFmt
            $sfd = New-Object System.Windows.Forms.SaveFileDialog
            if ($fmt -eq 'netscape') {
                $sfd.Filter = 'Netscape cookie.txt (*.txt)|*.txt'
                $sfd.FileName = ($siteName + '_cookie.txt')
            } else {
                $sfd.Filter = 'JSON (*.json)|*.json'
                $sfd.FileName = ($siteName + '_cookie.json')
            }
            if ($sfd.ShowDialog() -ne 'OK') { return }
            $out = Invoke-PatchPy @($finder, '--export-cookie', $siteName, '--format', $fmt, '--out', $sfd.FileName)
            Show-AppMessageBox($dlg, $out.Trim(), '导出 cookie') | Out-Null
        })

        $btnClose.Add_Click({ $dlg.Close() })

        foreach ($c in @($hint, $rbJson, $rbNs, $btnCopy, $btnSave, $btnClose)) {
            [void]$dlg.Controls.Add($c)
        }
        [void](Show-AppDialog $dlg $f)
        $dlg.Dispose()
    }

    $setAllSites = {
        param([bool]$Target)
        $lv = $script:SitesCtx.lv
        $updTip = $script:SitesCtx.updTip
        $script:SitesLoading = $true
        $lv.BeginUpdate()
        try {
            foreach ($it in $lv.Items) { $it.Checked = $Target }
        } finally {
            $lv.EndUpdate()
            $script:SitesLoading = $false
        }
        $script:SitesDirty = $true
        & $updTip
    }

    $btnAll.Add_Click({ & $script:SitesCtx.setAllSites $true })
    $btnNone.Add_Click({ & $script:SitesCtx.setAllSites $false })

    $lv.Add_ItemChecked({
        param($snd, $evt)
        $updTip = $script:SitesCtx.updTip
        if ($script:SitesLoading) { return }
        $script:SitesDirty = $true
        & $updTip
    })

    if ($embedInWorkspace) { $btnClose.Text = '返回主菜单' }

    # 关窗时把勾选写回 sites.json —— 一次提交全部，只调一个 python 进程
    $saveOn = {
        $lv = $script:SitesCtx.lv
        $here = $script:SitesCtx.here
        $finder = $script:SitesCtx.finder
        $arr = New-Object System.Collections.ArrayList
        foreach ($it in $lv.Items) {
            [void]$arr.Add(@{ name = [string]$it.Text; on = [bool]$it.Checked })
        }
        $tmp = Join-Path $here '输出\_sites_on.json'
        try {
            $json = ConvertTo-Json -InputObject @($arr.ToArray()) -Compress
            [IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
        } catch {
            return
        }
        $out = Invoke-PatchPy @($finder, '--save-sites-on', $tmp)
        Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue
        if ($out -notmatch '已保存勾选') { Write-ConsoleLine $out.Trim() }
    }

    # 返回/关窗时不能同步等待 Python：后端偶发耗时会让按钮像“点了没反应”。
    # 先落 JSON，再分离启动保存进程，UI 立即关闭；保存结果由 patch_finder 写回 sites.json。
    $saveOnAsync = {
        $lv = $script:SitesCtx.lv
        $here = $script:SitesCtx.here
        $finder = $script:SitesCtx.finder
        if (-not $script:SitesDirty -or $lv.Items.Count -eq 0) { return }
        $script:SitesDirty = $false
        $arr = New-Object System.Collections.ArrayList
        foreach ($it in $lv.Items) {
            [void]$arr.Add(@{ name = [string]$it.Text; on = [bool]$it.Checked })
        }
        $tmp = Join-Path $here '输出\_sites_on.json'
        try {
            $json = ConvertTo-Json -InputObject @($arr.ToArray()) -Compress
            [IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $script:PyExe
            $psi.WorkingDirectory = $here
            $psi.UseShellExecute = $false
            $psi.CreateNoWindow = $true
            $psi.Arguments = '"' + $finder + '" --save-sites-on "' + $tmp + '"'
            [void][System.Diagnostics.Process]::Start($psi)
        } catch {
            Write-DiagFile ("网站勾选异步保存启动失败：" + ($_ | Out-String))
        }
    }

    $f.add_FormClosing({
        param($snd, $evt)
        $shotPath = $script:SitesCtx.shotPath
        $saveOnAsync = $script:SitesCtx.saveOnAsync
        if ($shotPath) { return }
        try { & $saveOnAsync } catch { Write-DiagFile ("网站关窗保存异常：" + ($_ | Out-String)) }
    })

    $btnClose.Add_Click({
        # 只设置 DialogResult，由 WinForms 走标准 FormClosing/FormClosed/模态拆解；
        # 不要在 Click 里同步保存，也不要 Hide()+Close() 重入关闭流程。
        $f = $script:SitesCtx.f
        $f.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
        # 内嵌时走 Show-AppPage，是 modeless：设 DialogResult 不会自己关窗（那是 ShowDialog 才有的行为），
        # 这里补一次 Close；模态分支不重复 Close，避免重入关闭流程。
        if (-not $f.Modal) { $f.Close() }
    })

    # 右键菜单：行操作统一从这里进
    $siteMenu = New-Object System.Windows.Forms.ContextMenuStrip
    $siteMenu.ShowImageMargin = $false
    $siteMenu.Font = New-Object System.Drawing.Font($F_MAIN, 9.5)
    $siteMenu.Renderer = New-Object Scarlet.DarkMenuRenderer
    $siteMenu.BackColor = $C_RAIL

    $mOpen = New-Object System.Windows.Forms.ToolStripMenuItem
    $mOpen.Text = '打开该站'
    $mOpen.Padding = New-Object System.Windows.Forms.Padding(14, 5, 14, 5)
    $mOpen.Add_Click({ & $script:SitesCtx.actOpen })
    $mTest = New-Object System.Windows.Forms.ToolStripMenuItem
    $mTest.Text = '试搜选中'
    $mTest.Padding = New-Object System.Windows.Forms.Padding(14, 5, 14, 5)
    $mTest.Add_Click({ & $script:SitesCtx.actTest })
    $mLogin = New-Object System.Windows.Forms.ToolStripMenuItem
    $mLogin.Text = '登录窗口'
    $mLogin.Padding = New-Object System.Windows.Forms.Padding(14, 5, 14, 5)
    $mLogin.Add_Click({ & $script:SitesCtx.actLogin })
    $mSync = New-Object System.Windows.Forms.ToolStripMenuItem
    $mSync.Text = '保存浏览器登录态'
    $mSync.Padding = New-Object System.Windows.Forms.Padding(14, 5, 14, 5)
    $mSync.Add_Click({ & $script:SitesCtx.actSync })
    $sep1 = New-Object System.Windows.Forms.ToolStripSeparator
    $mImport = New-Object System.Windows.Forms.ToolStripMenuItem
    $mImport.Text = '导入 cookie…'
    $mImport.Padding = New-Object System.Windows.Forms.Padding(14, 5, 14, 5)
    $mImport.Add_Click({ & $script:SitesCtx.actImport })
    $mExport = New-Object System.Windows.Forms.ToolStripMenuItem
    $mExport.Text = '导出 cookie…'
    $mExport.Padding = New-Object System.Windows.Forms.Padding(14, 5, 14, 5)
    $mExport.Add_Click({ & $script:SitesCtx.actExport })
    $sep2 = New-Object System.Windows.Forms.ToolStripSeparator
    $mDel = New-Object System.Windows.Forms.ToolStripMenuItem
    $mDel.Text = '删除选中'
    $mDel.Padding = New-Object System.Windows.Forms.Padding(14, 5, 14, 5)
    $mDel.Add_Click({ & $script:SitesCtx.actDel })

    [void]$siteMenu.Items.AddRange([System.Windows.Forms.ToolStripItem[]]@($mOpen, $mTest, $mLogin, $mSync, $sep1, $mImport, $mExport, $sep2, $mDel))

    $siteMenu.add_Opening({
        param($s, $e)
        $ctrl = $s.SourceControl
        if ($null -eq $ctrl) { return }
        $pt = $ctrl.PointToClient([System.Windows.Forms.Cursor]::Position)
        $hit = $ctrl.GetItemAt($pt.X, $pt.Y)
        if ($null -eq $hit) {
            if ($ctrl.SelectedItems.Count -gt 0) { $hit = $ctrl.SelectedItems[0] }
        }
        if ($null -eq $hit) { $e.Cancel = $true; return }
        $ctrl.SelectedItems.Clear()
        $hit.Selected = $true
    })
    $lv.ContextMenuStrip = $siteMenu

    foreach ($c in @($btnAdd, $btnImportSites, $btnExportSites, $btnSub, $btnSubUpdate, $btnAll, $btnNone, $btnClose)) {
        [void]$bottom.Controls.Add($c)
    }
    [void]$f.Controls.Add($lv)
    [void]$f.Controls.Add($tip)
    [void]$f.Controls.Add($bottom)
    # 统一页头 + 暗色列表 + 主题按钮：跟找游戏 / 资源下载 / 补丁搜索三页对齐版式。
    # 这一步做三件事：
    #   ① 顶部加统一页头（◆ + 眉标 + 标题）；
    #   ② 列表换成暗色自绘表头（去掉系统浅色表头）；
    #   ③ 底部 8 个自造配色按钮换成主题色板（宝石角标是自绘画质，不受影响）。
    Initialize-SecondaryPage $f '网站清单' 'SITE MANIFEST'
    # 放在 Initialize-SecondaryPage 之后：它会把列表挪进新的容器，滚动条得挂到新容器上
    [void](Add-ThemedScrollBar -ListView $lv)

    $script:SitesCtx.initialLoaded = $false
    $loadOnce = {
        if ($script:SitesCtx.initialLoaded) { return }
        $script:SitesCtx.initialLoaded = $true
        $reload = $script:SitesCtx.reload
        $tip = $script:SitesCtx.tip
        $f = $script:SitesCtx.f
        try {
            & $reload -NoBackend
        } catch {
            $script:SitesCtx.initialLoaded = $false
            try { Write-DiagFile ("网站清单加载异常：" + ($_ | Out-String)) } catch { }
            $tip.Text = '  网站列表加载失败：' + $_.Exception.Message
            Show-AppMessageBox($f, $_.Exception.ToString(), '网站清单加载异常') | Out-Null
        }
    }

    # 统一登记：事件处理器从这里取脚本块，不再依赖 Show-Sites 的函数局部变量
    $script:SitesCtx.est = $est
    $script:SitesCtx.updTip = $updTip
    $script:SitesCtx.renderRows = $renderRows
    $script:SitesCtx.reload = $reload
    $script:SitesCtx.actExportSites = $actExportSites
    $script:SitesCtx.actImportSites = $actImportSites
    $script:SitesCtx.actSubAdd = $actSubAdd
    $script:SitesCtx.actSubUpdate = $actSubUpdate
    $script:SitesCtx.actDel = $actDel
    $script:SitesCtx.actOpen = $actOpen
    $script:SitesCtx.actTest = $actTest
    $script:SitesCtx.actLogin = $actLogin
    $script:SitesCtx.actSync = $actSync
    $script:SitesCtx.actImport = $actImport
    $script:SitesCtx.actExport = $actExport
    $script:SitesCtx.setAllSites = $setAllSites
    $script:SitesCtx.saveOn = $saveOn
    $script:SitesCtx.saveOnAsync = $saveOnAsync
    $script:SitesCtx.loadOnce = $loadOnce

    $f.add_Shown({
        $loadOnce = $script:SitesCtx.loadOnce
        $shotPath = $script:SitesCtx.shotPath
        $f = $script:SitesCtx.f
        try { & $loadOnce } catch { Write-DiagFile ("网站页加载失败：" + ($_ | Out-String)) }

        if ($shotPath) {
            $tm = New-Object System.Windows.Forms.Timer
            $tm.Tag = @{ Form = $f; Path = $shotPath }
            $tm.Interval = 600
            $tm.add_Tick({
                param($snd, $evt)
                $snd.Stop()
                $ff = $snd.Tag.Form
                $pp = $snd.Tag.Path
                try {
                    $bmp = New-Object System.Drawing.Bitmap $ff.Width, $ff.Height
                    $ff.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle 0, 0, $ff.Width, $ff.Height))
                    $bmp.Save($pp)
                    $bmp.Dispose()
                } catch { }
                try { $ff.Close() } catch { }
            })
            $tm.Start()
        }
    })

    # 导航模式统一：内嵌时挂到主窗口右侧工作区（Show-AppPage），独立时退化成模态独立窗。
    # 老写法是内嵌也走 ShowDialog($hostForm)：模态会把 owned 弹层立刻 deactivate，
    # 展开态根本截不到；关窗后主窗口还可能残留禁用，只能再补一次 EnableWindow 兜底。
    # 换成 Show-AppPage 后这些补丁（Win32.SiteWindowEnable 那段）一并删掉。
    # 页面关掉后清掉上下文，别让下一页拿到上一页的控件引用。
    # 收尾和 siteEmbedForm 清理放在同一个处理器里：两个处理器分开写的话，
    # 先跑的那个把 $script:SitesCtx 置空，后一个就读不到 $script:SitesCtx.f 了。
    $f.add_FormClosed({
        if ($null -ne $script:SitesCtx) {
            if ($script:siteEmbedForm -eq $script:SitesCtx.f) { $script:siteEmbedForm = $null }
            $script:SitesCtx = $null
        }
    })

    if ($embedInWorkspace) {
        Set-EmbeddedBackButton $f $btnClose
        $script:SitesClosing = $false
        $script:siteEmbedForm = $f
        Show-AppPage $f $ownerForm
    } else {
        [void](Show-AppDialog $f $ownerForm -CenterInWorkspace)
    }
}

# 多标签选择窗：勾几个类型，只列同时带这些标签的作品（2DFan 标签页不支持组合，交集由后端本地算）
function Show-TagPicker($ownerForm, $allTags, [string[]]$preset = @(), [bool]$presetHuman = $false) {
    $resp = @{ list = @(); human = $presetHuman }
    $checked = @{}
    foreach ($p in @($preset)) { if ($p) { $checked[[string]$p] = $true } }

    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = '选类型（可多选）'
    $dlg.StartPosition = 'CenterParent'
    $dlg.ClientSize = New-Object System.Drawing.Size(420, 574)
    $dlg.MinimumSize = New-Object System.Drawing.Size(404, 556)
    $dlg.BackColor = $C_PANEL
    $dlg.ForeColor = $C_INK
    $dlg.Font = New-Object System.Drawing.Font($F_MAIN, 9)
    $dlg.ShowInTaskbar = $false
    $dlg.TopMost = $true

    $hint = New-Object System.Windows.Forms.Label
    $hint.SetBounds(12, 8, 396, 20)
    $hint.Text = '勾 2 个以上 = 只列同时带这些标签的作品（取交集）'
    $hint.ForeColor = $C_GREY

    $boxFilter = New-Object System.Windows.Forms.TextBox
    $boxFilter.SetBounds(12, 32, 396, 26)
    $boxFilter.BackColor = $C_PANEL_HI
    $boxFilter.ForeColor = $C_INK
    $boxFilter.BorderStyle = 'FixedSingle'
    $boxFilter.Font = New-Object System.Drawing.Font($F_MAIN, 9.5)

    # 主题勾选列表替代系统 CheckedListBox：原生复选框是系统蓝方块，行底也是系统蓝高亮。
    # Items / SetItemChecked / ItemCheck 语义不变。
    $clb = New-Object Scarlet.ThemedCheckedListBox
    $clb.SetBounds(12, 64, 396, 392)
    $clb.CheckOnClick = $true
    $clb.BackColor = $C_BG
    $clb.ForeColor = $C_INK

    # 排序挪到主搜索条上了（那里一眼能看见），这里只留“只要人工汉化”这个低频开关
    $chkHuman = New-Object System.Windows.Forms.CheckBox
    $chkHuman.SetBounds(12, 464, 240, 24)
    $chkHuman.Text = '只看有人工汉化'
    $chkHuman.ForeColor = $C_INK
    $chkHuman.FlatStyle = 'Flat'
    $chkHuman.Checked = [bool]$presetHuman

    $cnt = New-Object System.Windows.Forms.Label
    $cnt.SetBounds(12, 494, 300, 20)
    $cnt.ForeColor = [System.Drawing.Color]::FromArgb(120, 200, 160)

    $btnOk = New-Object System.Windows.Forms.Button
    $btnOk.Text = '确定'
    $btnOk.SetBounds(12, 520, 100, 32)
    $btnOk.FlatStyle = 'Flat'
    $btnOk.FlatAppearance.BorderSize = 1
    $btnOk.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(70, 160, 110)
    $btnOk.BackColor = [System.Drawing.Color]::FromArgb(30, 108, 70)
    $btnOk.ForeColor = $C_INK
    $btnOk.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(46, 136, 94)
    $btnOk.Cursor = 'Hand'

    $btnClear = New-Object System.Windows.Forms.Button
    $btnClear.Text = '清空'
    $btnClear.SetBounds(120, 520, 90, 32)
    $btnClear.FlatStyle = 'Flat'
    $btnClear.FlatAppearance.BorderSize = 1
    $btnClear.FlatAppearance.BorderColor = $C_LINE
    $btnClear.BackColor = $C_LINE
    $btnClear.ForeColor = $C_INK
    $btnClear.FlatAppearance.MouseOverBackColor = $C_PANEL_HI
    $btnClear.Cursor = 'Hand'

    $btnCancel = New-Object System.Windows.Forms.Button
    $btnCancel.Text = '取消'
    $btnCancel.SetBounds(318, 520, 90, 32)
    $btnCancel.FlatStyle = 'Flat'
    $btnCancel.FlatAppearance.BorderSize = 1
    $btnCancel.FlatAppearance.BorderColor = $C_LINE
    $btnCancel.BackColor = $C_PANEL_HI
    $btnCancel.ForeColor = [System.Drawing.Color]::FromArgb(206, 202, 222)
    $btnCancel.FlatAppearance.MouseOverBackColor = $C_LINE
    $btnCancel.Cursor = 'Hand'

    # 过滤框一改就重建列表，勾选状态按 $checked 还原
    $rebuild = {
        $kw = ([string]$boxFilter.Text).Trim().ToLower()
        $clb.BeginUpdate()
        $clb.Items.Clear()
        foreach ($n in @($allTags)) {
            if ($kw -and -not ([string]$n).ToLower().Contains($kw)) { continue }
            $i = $clb.Items.Add([string]$n)
            if ($checked.ContainsKey([string]$n)) { $clb.SetItemChecked($i, $true) }
        }
        $clb.EndUpdate()
        $cnt.Text = '已选 ' + $checked.Count + ' 个'
    }

    $clb.add_ItemCheck({
        param($snd, $evt)
        $n = [string]$snd.Items[$evt.Index]
        if ("$($evt.NewValue)" -eq 'Checked') { $checked[$n] = $true } else { $checked.Remove($n) }
        $cnt.Text = '已选 ' + $checked.Count + ' 个'
    })
    $boxFilter.add_TextChanged({ & $rebuild })

    $btnClear.Add_Click({
        $checked.Clear()
        & $rebuild
    })
    $btnCancel.Add_Click({ $dlg.DialogResult = 'Cancel'; $dlg.Close() })
    $btnOk.Add_Click({
        $resp.list = @($checked.Keys | Sort-Object)
        $resp.human = [bool]$chkHuman.Checked
        $resp.ok = $true
        $dlg.DialogResult = 'OK'
        $dlg.Close()
    })

    $dlg.add_Shown({
        & $rebuild
        $boxFilter.Focus()
    })

    [void]$dlg.Controls.Add($hint)
    [void]$dlg.Controls.Add($boxFilter)
    [void]$dlg.Controls.Add($clb)
    [void]$dlg.Controls.Add($chkHuman)
    [void]$dlg.Controls.Add($cnt)
    [void]$dlg.Controls.Add($btnOk)
    [void]$dlg.Controls.Add($btnClear)
    [void]$dlg.Controls.Add($btnCancel)
    [void](Show-AppDialog $dlg $ownerForm -CenterInWorkspace)
    $dlg.Dispose()
    return $resp
}

function Show-SimilarGames([string]$gameName, $ownerForm = $null, [string]$shotPath = '', [string]$tagPreset = '', [string]$presetOrder = 'score', [bool]$presetHuman = $false, [string]$shotScreen = '', [int]$shotWidth = 0) {
    $here = $script:RootDir
    if (-not $here) { $here = (Get-Location).Path }
    $finder = Join-Path $here 'patch_finder.py'
    $tsv = Join-Path $here 'similar_games.tsv'
    $tsvAll = Join-Path $here 'similar_games_all.tsv'
    $tsvBrowse = Join-Path $here 'tag_browse.tsv'
    # 多选类型的结果放在这个容器里：$runSearch 与按钮事件共享读写，
    # 直接用普通变量会在事件作用域里被复制成局部，改了等于没改
    $tagState = @{ list = @(); order = $presetOrder; human = [bool]$presetHuman }
    if (-not (Test-Path -LiteralPath $finder)) {
        Show-AppMessageBox("找不到 patch_finder.py：$finder", '提示') | Out-Null
        return
    }

    $f = New-Object System.Windows.Forms.Form
    $f.Text = if ($gameName) { '同厂 / 同题材的游戏：' + $gameName } else { '找游戏 · 同厂 / 同题材' }
    $f.StartPosition = 'CenterParent'
    $f.Size = New-Object System.Drawing.Size($(if ($shotWidth -gt 0) { $shotWidth } else { 760 }), 520)
    $f.MinimumSize = New-Object System.Drawing.Size(700, 360)
    $f.BackColor = $C_PANEL
    $f.ForeColor = $C_INK
    $f.Font = New-Object System.Drawing.Font($F_MAIN, 9)
    $f.Tag = @{ RunSearch = $null }

    $tip = New-Object System.Windows.Forms.Label
    $tip.Dock = 'Top'
    $tip.Height = 64
    $tip.Text = if ($gameName) {
        '  全部网站：2DFan（作品目录）/ VNDB（同厂 + 评分票数）/ GGBases（本体仓库），再加网站清单里勾选的南+、F95zone、Steam、DLsite 等站。'
    } else {
        '  输名字回车 = 全部网站找同厂 / 同题材；选「类型」翻该类型的全站作品，后面的排序栏可换；点「＋」可叠多个类型取交集。'
    }
    $tip.ForeColor = $C_GREY
    $tip.TextAlign = 'MiddleLeft'

    # ---- 搜索条：不用关窗，换个名字直接搜 ----
    $searchPanel = New-Object System.Windows.Forms.Panel
    $searchPanel.Dock = 'Top'
    $searchPanel.Height = 44
    $searchPanel.BackColor = $C_PANEL

    $boxName = New-Object System.Windows.Forms.TextBox
    $boxName.SetBounds(12, 8, 600, 28)
    $boxName.BackColor = $C_PANEL_HI
    $boxName.ForeColor = $C_INK
    $boxName.BorderStyle = 'FixedSingle'
    $boxName.Font = New-Object System.Drawing.Font($F_MAIN, 9.5)
    $boxName.Text = $gameName

    $btnGo = New-Object System.Windows.Forms.Button
    $btnGo.Text = '搜索'
    $btnGo.SetBounds(624, 8, 100, 28)
    # 主按钮外观统一交给 Initialize-SecondaryPage（深红底 + 金边 + 白字），
    # 这里不再自己配色，免得跟别的页面的主按钮打架。
    $btnGo.Cursor = 'Hand'

    # 检索可能要几十秒，后端没有百分比；用跑马灯进度条表示“仍在工作”，避免像卡死。
    # 用自绘 FlatProgress：原生 ProgressBar 是灰底蓝块，跟暗底界面不搭；
    # 它的 Indeterminate 就是跑马灯模式，正好顶替原生 Style=Marquee。
    $searchProgress = New-Object Scarlet.FlatProgress
    $searchProgress.SetBounds(0, 41, 760, 3)
    $searchProgress.Anchor = 'Top,Left,Right'
    $searchProgress.Indeterminate = $false
    $searchProgress.Visible = $false

    # 在哪搜：全部（三站合起来）/ 单站
    # 用主题下拉替代系统 ComboBox：系统那个箭头是浅灰按钮，展开列表还带系统蓝高亮和白色系统滚动条
    $cbSrc = New-Object Scarlet.ThemedComboBox
    $cbSrc.Font = New-Object System.Drawing.Font($F_MAIN, 9)
    $cbSrc.SetBounds(492, 8, 122, 28)
    foreach ($srcName in @('全部网站', '2DFan', 'VNDB', 'GGBases')) { [void]$cbSrc.Items.Add($srcName) }
    $cbSrc.SelectedIndex = 0

    # 类型：选了具体类型就不用输游戏名，直接列该类型全站作品
    $cbTag = New-Object Scarlet.ThemedComboBox
    $cbTag.Font = New-Object System.Drawing.Font($F_MAIN, 9)
    $cbTag.SetBounds(356, 8, 128, 28)
    [void]$cbTag.Items.Add('不限类型')
    [void]$cbTag.Items.Add('全站 · 评分最高')
    [void]$cbTag.Items.Add('全站 · 最热')
    [void]$cbTag.Items.Add('全站 · 最新')
    # 类型清单从标签目录缓存读（首次没缓存就现抓一次）
    try {
        $tagJson = Join-Path $here 'tags_index.json'
        if (-not (Test-Path -LiteralPath $tagJson)) {
            [void](Invoke-PatchPy @($finder, '--tags'))
        }
        if (Test-Path -LiteralPath $tagJson) {
            $tj = Get-Content -LiteralPath $tagJson -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($t in @($tj.tags)) {
                if ([int]$t.count -ge 100) { [void]$cbTag.Items.Add([string]$t.name) }
            }
        }
    } catch { }
    $cbTag.SelectedIndex = 0
    # 验收实拍时要弹下拉面板，控件挂到窗体 Tag 上给截图逻辑取用
    try { $f.Tag.Combo = $cbTag } catch { }

    # 排序：和类型并排放，切了立刻重搜；选了「全站 · 最热 / 最新」时这栏置灰（那两项自带排序）
    $cbOrderBar = New-Object Scarlet.ThemedComboBox
    $cbOrderBar.Font = New-Object System.Drawing.Font($F_MAIN, 9)
    $cbOrderBar.SetBounds(416, 8, 100, 28)
    foreach ($o in @('综合评分', '最热', '最新发售')) { [void]$cbOrderBar.Items.Add($o) }
    $cbOrderBar.SelectedIndex = 0
    switch ($presetOrder) {
        'hot' { $cbOrderBar.SelectedIndex = 1 }
        'new' { $cbOrderBar.SelectedIndex = 2 }
        default { $cbOrderBar.SelectedIndex = 0 }
    }

    # 多选类型：点开勾几个标签，只列同时带这些标签的作品
    # 外观走统一次级按钮（暗底 + 描边），不再自造紫色，保持和别的页面同一套按钮语言
    $btnTagPick = New-Object System.Windows.Forms.Button
    $btnTagPick.Text = '＋'
    $btnTagPick.SetBounds(492, 8, 36, 28)
    $btnTagPick.Cursor = 'Hand'

    # 换单选就把多选清掉，两种入口不叠着生效
    $cbTag.add_SelectedIndexChanged({
        if ($tagState.list.Count -gt 0) { $tagState.list = @() }
        $btnTagPick.Text = '＋'
        # 从「全站 · …」切回具体类型时，把排序栏恢复成用户自己的设置（否则一直是灰的）
        if (-not $cbOrderBar.Enabled) {
            $tagState.quiet = $true
            $want = switch ([string]$tagState.order) { 'hot' { 1 } 'new' { 2 } default { 0 } }
            $cbOrderBar.SelectedIndex = $want
            $tagState.quiet = $false
            $cbOrderBar.Enabled = $true
        }
    }.GetNewClosure())
    $btnTagPick.Add_Click({
        $all = @($cbTag.Items | Select-Object -Skip 4 | ForEach-Object { [string]$_ })
        $pre = @($tagState.list)
        if ($pre.Count -eq 0) {
            $cur0 = [string]$cbTag.SelectedItem
            if ($cur0 -and $cur0 -ne '不限类型' -and $cur0 -notlike '全站 *') { $pre = @($cur0) }
        }
        $r = Show-TagPicker $f $all $pre ([bool]$tagState.human)
        if (-not $r.ok) { return }
        # 人工汉化对单选类型也一样生效，先存设置
        $tagState.human = [bool]$r.human
        $picked = @($r.list)
        if ($picked.Count -gt 0) {
            # 先归零单选（会触发上面的清理），再写多选，否则刚写进去就被清掉
            $cbTag.SelectedIndex = 0
            $tagState.list = @($picked)
$btnTagPick.Text = '＋'
        } else {
            $tagState.list = @()
            $btnTagPick.Text = '＋'
        }
        # 只改了人工汉化、没勾类型：当前有单选类型就照新设置重搜一遍
        $cur1 = [string]$cbTag.SelectedItem
        if ($tagState.list.Count -gt 0 -or ($cur1 -and $cur1 -ne '不限类型')) { & $f.Tag.RunSearch '' }
    }.GetNewClosure())

    # 面板 Dock 之后宽度才定，锚点会按初始尺寸算偏；直接按当前宽度摆
    # 间距统一 8px；窗口再窄输入框也留 120px，右侧控件不会互相压上
    # 下拉宽度按实际字体量出来（AutoWidthForItems），系统 DPI 不是 100% 时也不会把字截成省略号
    $applySearchLayout = {
            param($snd, $evt)
            $w = $snd.ClientSize.Width
            $gap = 8
            $cbOrderBar.Width = [Math]::Max(100, $cbOrderBar.AutoWidthForItems(0))
            $cbSrc.Width = [Math]::Max(110, $cbSrc.AutoWidthForItems(0))
            $cbTag.Width = [Math]::Max(120, $cbTag.AutoWidthForItems(140))
            $btnGo.Left = $w - $btnGo.Width - 12
            $cbSrc.Left = $btnGo.Left - $cbSrc.Width - $gap
            $cbOrderBar.Left = $cbSrc.Left - $cbOrderBar.Width - $gap
            $btnTagPick.Left = $cbOrderBar.Left - $btnTagPick.Width - $gap
            $cbTag.Left = $btnTagPick.Left - $cbTag.Width - $gap
            $boxName.Left = 12
            $boxName.Width = [Math]::Max(120, $cbTag.Left - $gap - 12)
    }.GetNewClosure()
    $searchPanel.add_Resize($applySearchLayout)

    [void]$searchPanel.Controls.Add($boxName)
    [void]$searchPanel.Controls.Add($cbTag)
    [void]$searchPanel.Controls.Add($btnTagPick)
    [void]$searchPanel.Controls.Add($cbOrderBar)
    [void]$searchPanel.Controls.Add($cbSrc)
    [void]$searchPanel.Controls.Add($btnGo)
    [void]$searchPanel.Controls.Add($searchProgress)

    $lv = New-Object System.Windows.Forms.ListView
    $lv.Dock = 'Fill'
    $lv.View = 'Details'
    $lv.FullRowSelect = $true
    $lv.MultiSelect = $false
    $lv.HideSelection = $false
    $lv.BackColor = $C_LOG
    $lv.ForeColor = [System.Drawing.Color]::FromArgb(206, 202, 222)
    $lv.BorderStyle = 'None'
    foreach ($cc in @(@('来源', 82), @('关系', 190), @('标题', 460))) {
        [void]$lv.Columns.Add($cc[0], [int]$cc[1])
    }
    # 标题列跟着窗口宽度伸缩：列宽写死的话宽屏下右边空一大块，跟游戏清单页的处理一致
    $syncFindColumns = {
        try {
            $clientW = [int]$lv.ClientSize.Width
            if ($clientW -le 0) { return }
            $w = [Math]::Max(220, $clientW - 82 - 190 - 6)
            if ([int]$lv.Columns[2].Width -ne $w) { $lv.Columns[2].Width = $w }
        } catch { }
    }.GetNewClosure()
    $lv.add_Resize($syncFindColumns)

    $bottom = New-Object System.Windows.Forms.Panel
    $bottom.Dock = 'Bottom'
    $bottom.Height = 50
    $bottom.BackColor = $C_PANEL

    $btnOpen = New-Object System.Windows.Forms.Button
    $btnOpen.Text = '打开选中作品页'
    $btnOpen.SetBounds(10, 9, 130, 32)
    $btnOpen.FlatStyle = 'Flat'
    $btnOpen.FlatAppearance.BorderSize = 1
    $btnOpen.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(104, 144, 200)
    $btnOpen.BackColor = [System.Drawing.Color]::FromArgb(34, 74, 138)
    $btnOpen.ForeColor = $C_INK
    $btnOpen.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(62, 102, 166)
    $btnOpen.Cursor = 'Hand'
    $btnOpen.Add_Click({
        param($snd, $evt)
        if ($lv.SelectedItems.Count -eq 0) { Show-AppMessageBox($f, '先在列表里选一行。', '提示') | Out-Null; return }
        $lnk = [string]$lv.SelectedItems[0].Tag.link
        if ($lnk) { Start-Process $lnk }
    }.GetNewClosure())

    $btnDl = New-Object System.Windows.Forms.Button
    $btnDl.Text = '看这款有什么可下'
    $btnDl.SetBounds(148, 9, 160, 32)
    $btnDl.FlatStyle = 'Flat'
    $btnDl.FlatAppearance.BorderSize = 1
    $btnDl.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(94, 162, 170)
    $btnDl.BackColor = [System.Drawing.Color]::FromArgb(24, 92, 100)
    $btnDl.ForeColor = $C_INK
    $btnDl.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(46, 122, 132)
    $btnDl.Cursor = 'Hand'
    $btnDl.Add_Click({
        param($snd, $evt)
        if ($lv.SelectedItems.Count -eq 0) { Show-AppMessageBox($f, '先在列表里选一行。', '提示') | Out-Null; return }
        $tag = $lv.SelectedItems[0].Tag
        if ([string]$tag.site -eq 'GGBases') {
            Show-AppMessageBox($f, '这是 GGBases 的本体条目（不是 2DFan 作品）：双击打开条目页，页上点「磁力鏈結」。', '提示') | Out-Null
            return
        }
        $subSid = [string]$tag.sid
        if (-not $subSid) {
            Show-AppMessageBox($f, '这条结果没有作品 ID，查不了下载清单。双击这一行打开来源页看下载。', '提示') | Out-Null
            return
        }
        # 只有 2DFan 的作品页才有「补丁 / 存档 / 本体」清单；
        # 找游戏页的结果以 VNDB 为主，直接去查会得到一句含糊的「抓不到」，这里按来源说清楚
        if ([string]$tag.site -ne '2DFan') {
            Show-AppMessageBox($f, ("这是 " + [string]$tag.site + " 的条目，只有 2DFan 的作品页才有可下载清单。" +
                "`n`n双击这一行打开来源页，下载的东西在页面里自己找。"), '提示') | Out-Null
            return
        }
        Show-SubjectDownloads $subSid ([string]$tag.title) $f
    }.GetNewClosure())


    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = '关闭'
    $btnClose.SetBounds(316, 9, 100, 32)
    $btnClose.FlatStyle = 'Flat'
    $btnClose.FlatAppearance.BorderSize = 1
    $btnClose.FlatAppearance.BorderColor = $C_GREY
    $btnClose.BackColor = $C_LINE
    $btnClose.ForeColor = $C_INK
    $btnClose.FlatAppearance.MouseOverBackColor = $C_GREY
    $btnClose.Cursor = 'Hand'
    $btnClose.Add_Click({ $f.Close() }.GetNewClosure())

    [void]$bottom.Controls.Add($btnOpen)
    [void]$bottom.Controls.Add($btnDl)
    
    [void]$bottom.Controls.Add($btnClose)

    $lv.Add_DoubleClick({
        if ($lv.SelectedItems.Count -eq 0) { return }
        $lnk = [string]$lv.SelectedItems[0].Tag.link
        if ($lnk) { Start-Process $lnk }
    }.GetNewClosure())

    [void]$f.Controls.Add($lv)
    [void]$f.Controls.Add($tip)
    [void]$f.Controls.Add($searchPanel)
    [void]$f.Controls.Add($bottom)
    Initialize-SecondaryPage $f '找游戏' 'GAME DISCOVERY'
    # 统一暗色主题滚动条：盖掉系统浅灰条，滚动行为不变
    # 放在 Initialize-SecondaryPage 之后：它会把列表挪进新的容器，滚动条得挂到新容器上
    [void](Add-ThemedScrollBar -ListView $lv)

    # GetNewClosure 后的搜索闭包进入独立模块作用域，按函数名找不到外层脚本函数；
    # 这里在原脚本作用域捕获函数体，搜索时统一用 $searchApi 调用。
    $searchApi = @{
        GetConsoleEncoding  = ${function:Get-ConsoleEncoding}
        SetConsoleUtf8     = ${function:Set-ConsoleUtf8}
        RestoreConsole     = ${function:Restore-ConsoleEncoding}
        CacheFingerprint   = ${function:Get-CacheFingerprint}
        QueryCacheGet      = ${function:Get-QueryCache}
        QueryCacheSet      = ${function:Set-QueryCache}
        InvokePatchPy      = ${function:Invoke-PatchPy}
    }

    # 一次查询：选了类型 → 按类型列全站作品；没选 → 三站找同厂 / 同题材
    $runSearch = {
        param($q)
        $q = ([string]$q).Trim()
        $tagSel = [string]$cbTag.SelectedItem
        $srcName = [string]$cbSrc.SelectedItem
        $multi = @($tagState.list)
        $multiMode = ($multi.Count -ge 2)
        $isBrowse = $multiMode -or ($tagSel -and $tagSel -ne '不限类型')
        if (-not $isBrowse -and -not $q) { return }
        $label = if ($multiMode) { $multi -join ' + ' } else { $tagSel }
        $srcFlag = switch ($srcName) {
            '2DFan' { '2dfan' }
            'VNDB' { 'vndb' }
            'GGBases' { 'gg' }
            default { 'all' }
        }
        $btnGo.Enabled = $false
        $searchProgress.Visible = $true
        $searchProgress.Indeterminate = $true
        $f.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
        $tip.Text = if ($isBrowse) { "  正在列「$label」的作品…" + $(if ($multiMode) { '（多标签取交集，第一次要核对作品页，约 20-60 秒）' } else { '' }) } else { "  正在「$srcName」查「$q」的同厂 / 同题材作品…（全站检索，约 20-40 秒）" }
        $f.Text = if ($isBrowse) { '找游戏 · ' + $label } else { '找游戏（' + $srcName + '）：' + $q }
        [Scarlet.ScarletPump]::Drain()
        $enc0 = & $searchApi.GetConsoleEncoding
        $raw = ''
        $rows = @()
        $ordLabel = '按综合评分'
        try {
            & $searchApi.SetConsoleUtf8
            $target = $tsvAll
            if ($isBrowse) {
                $tagArg = $label
                # 排序 / 人工汉化来自「＋」窗里的设置，对单选类型也生效；
                # 三个「全站 · …」固定项自带排序，会覆盖设置
                $ord = [string]$tagState.order
                if (-not $ord) { $ord = 'score' }
                if ($multiMode) { $tagArg = ($multi -join '|') }
                switch ($tagSel) {
                    '全站 · 评分最高' { $tagArg = 'all'; $ord = 'score' }
                    '全站 · 最热' { $tagArg = 'all'; $ord = 'hot' }
                    '全站 · 最新' { $tagArg = 'all'; $ord = 'new' }
                }
                # 固定项自带排序：把这栏拨到对应值并置灰，免得两处说法打架
                if ($tagSel -like '全站 *') {
                    $wantIdx = switch ($tagSel) { '全站 · 最热' { 1 } '全站 · 最新' { 2 } default { 0 } }
                    $tagState.quiet = $true
                    if ($cbOrderBar.SelectedIndex -ne $wantIdx) { $cbOrderBar.SelectedIndex = $wantIdx }
                    $cbOrderBar.Enabled = $false
                    $tagState.quiet = $false
                } else {
                    $cbOrderBar.Enabled = $true
                }
                $scope = if ($tagSel -like '全站 *') { '全站' } else { '' }
                $ordLabel = $scope + $(switch ($ord) { 'hot' { '按热度' } 'new' { '按发售日' } default { '按综合评分' } })
                if ($tagState.human) { $ordLabel = $ordLabel + ' · 只要人工汉化' }
                $target = $tsvBrowse
                $extra = @('--browse', $tagArg, '--order', $ord)
                if ($tagState.human) { $extra += '--human' }
            } else {
                $extra = @('--discover-all', $q, '--src', $srcFlag)
            }
            $fp = & $searchApi.CacheFingerprint @('search', [string]$isBrowse, $tagArg, $ord, [string]$tagState.human, $srcFlag, $q)
            $cachedTsv = & $searchApi.QueryCacheGet $fp
            if ($cachedTsv) {
                # 缓存命中：跳过后端联网，直接复用上次结果表
                if (Test-Path -LiteralPath $cachedTsv) {
                    $rows = @(Import-Csv -LiteralPath $cachedTsv -Delimiter "`t" -Encoding UTF8)
                }
            } else {
                # 先删旧表：跑失败时不能读到上一次的结果，那样看着像成功
                # 报错重试一次：脚本正在被改写时 python 会读到半截文件报 SyntaxError，隔一下就好
                for ($k = 0; $k -lt 2; $k++) {
                    Remove-Item -LiteralPath $target -ErrorAction SilentlyContinue
                    $raw = & $searchApi.InvokePatchPy (@($finder) + $extra)
                    if ($raw -notmatch 'Traceback|SyntaxError') { break }
                    if ($k -eq 0) { Start-Sleep -Milliseconds 800 }
                }
                if (Test-Path -LiteralPath $target) {
                    $rows = @(Import-Csv -LiteralPath $target -Delimiter "`t" -Encoding UTF8)
                    & $searchApi.QueryCacheSet $fp $target
                }
            }
        } catch {
            $raw = $_.Exception.Message
        } finally {
            & $searchApi.RestoreConsole $enc0
            $searchProgress.Indeterminate = $false
            $searchProgress.Visible = $false
            $f.Cursor = [System.Windows.Forms.Cursors]::Default
            $btnGo.Enabled = $true
        }
        try {
        $lv.BeginUpdate()
        $lv.Items.Clear()
        foreach ($r in $rows) {
            $item = New-Object System.Windows.Forms.ListViewItem([string]$r.site)
            [void]$item.SubItems.Add([string]$r.rel)
            $tTitle = [string]$r.title
            # 类型浏览时把评分 / 厂牌一起显示，不然一列光标题看不出好坏
            if ($isBrowse -and [string]$r.note) { $tTitle = $tTitle + '    ' + [string]$r.note }
            [void]$item.SubItems.Add($tTitle)
            $item.Tag = $r
            [void]$lv.Items.Add($item)
        }
        $lv.EndUpdate()
        if ($rows.Count -gt 0) {
            if ($isBrowse) {
                $tip.Text = "  「" + $label + "」第 1 页 " + $rows.Count + " 条（" + $ordLabel + $(if ($multiMode) { ' · 交集' } else { '' }) + "）" + "`n" +
                    "  双击打开作品页；选中后点「看这款有什么可下」查补丁 / 存档"
            } else {
                # 起点只报 2DFan 那条（中文名认得出），VNDB 是罗马音、写上去两行就挤爆了
                $seedText = ''
                $seedLine = (@($raw -split "`n" | Where-Object { $_ -match '^起点（2DFan）' }) | Select-Object -First 1)
                if ($seedLine) {
                    $seedText = ($seedLine -replace '^起点（2DFan）:\s*', '').Trim()
                } else {
                    $anySeed = (@($raw -split "`n" | Where-Object { $_ -match '^起点（' }) | Select-Object -First 1)
                    if ($anySeed) { $seedText = (($anySeed -replace '^起点（', '') -replace '）:\s*', '：').Trim() }
                }
                if ($seedText.Length -gt 44) { $seedText = $seedText.Substring(0, 44) + '…' }
                $bySite = (@($rows | Group-Object site | ForEach-Object { "$($_.Name) $($_.Count)" }) -join ' / ')
                $line1 = if ($seedText) { '  起点：' + $seedText } else { '  ' }
                $tip.Text = $line1 + "`n  「" + $q + "」共 " + $rows.Count + " 条（" + $bySite + "）  双击打开来源页"
            }
        } else {
            # 报错时第一行永远是 "Traceback (most recent call last):"，要看最后一行才有用
            $tbLine = (@($raw -split "`n") |
                Where-Object { $_.Trim() -and $_ -notmatch '已载入登录态|^Traceback|^\s+File "|^\s{4}\S' } |
                Select-Object -Last 1)
            $why = if ($tbLine) { $tbLine.Trim() } else { '没有结果' }
            if ($raw -match 'Traceback') {
                try {
                    $raw | Out-File -LiteralPath (Join-Path $here '输出\最后错误.txt') -Encoding UTF8
                    $why = $why + '  （完整报错见 输出\最后错误.txt）'
                } catch { }
            }
            if ($why.Length -gt 96) { $why = $why.Substring(0, 96) + '…' }
            $tip.Text = if ($isBrowse) { "  「" + $label + "」没拿到：" + $why } else { "  「$q」没找到：" + $why }
        }
        } catch {
            # 填表 / 提示阶段任何 .NET 异常都接住：清空列表、落盘完整堆栈，降级成提示而不是弹未处理框
            try {
                $lv.BeginUpdate(); $lv.Items.Clear(); $lv.EndUpdate()
                $_.Exception.ToString() | Out-File -LiteralPath (Join-Path $here '输出\最后错误.txt') -Encoding UTF8
                $tip.Text = "  界面出错：" + $_.Exception.Message
            } catch { }
        }
    }.GetNewClosure()
    $f.Tag.RunSearch = $runSearch

    $btnGo.Add_Click({
        & $runSearch $boxName.Text
    }.GetNewClosure())

    # 排序换了：只要现在是「按类型浏览」就立刻重搜，不用再点一次搜索
    $cbOrderBar.add_SelectedIndexChanged({
        if ($tagState.quiet) { return }
        $tagState.order = @('score', 'hot', 'new')[[Math]::Max(0, $cbOrderBar.SelectedIndex)]
        $cur = [string]$cbTag.SelectedItem
        $inBrowse = ($tagState.list.Count -ge 2) -or ($cur -and $cur -ne '不限类型' -and $cur -notlike '全站 *')
        if ($inBrowse) { & $runSearch '' }
    }.GetNewClosure())
    $boxName.Add_KeyDown({
        param($snd, $evt)
        if ($evt.KeyCode -eq [System.Windows.Forms.Keys]::Enter) {
            $evt.SuppressKeyPress = $true
            & $runSearch $snd.Text
        }
    }.GetNewClosure())

    # 先开窗再查，避免点完菜单界面像卡住一样没动静；没有起始名字就先让用户自己输入
    $f.add_Shown({
        # 面板拿到真实宽度后再排一次：这时才量得到最终字号下的下拉宽度
        try { & $applySearchLayout $searchPanel $null } catch { }
        if ($tagPreset) {
            if ($tagPreset -match '\|') {
                # 验收/命令行传多标签：先归零单选再写多选，顺序反了会被 SelectedIndexChanged 清掉
                $cbTag.SelectedIndex = 0
                $tagState.list = @($tagPreset -split '\|' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
            } else {
                $idx = $cbTag.Items.IndexOf($tagPreset)
                if ($idx -ge 0) { $cbTag.SelectedIndex = $idx }
            }
            & $runSearch ''
        } elseif ($gameName) {
            & $runSearch $gameName
        } else {
            $boxName.Focus()
            $boxName.SelectAll()
        }
        # 验收用：把这一窗画成 PNG 再自关（-ShotSimilar 触发）
        if ($shotPath -or $shotScreen) {
            $tm = New-Object System.Windows.Forms.Timer
            $tm.Tag = @{ Form = $f; Path = $shotPath; Screen = $shotScreen; Phase = 0 }
            $tm.Interval = 600
            # 只用 sender + Tag，避免闭包取不到外层变量
            $tm.add_Tick({
                param($snd, $evt)
                $snd.Stop()
                $ff = $snd.Tag.Form
                $pp = $snd.Tag.Path
                $sc = $snd.Tag.Screen
                try {
                    if ($sc) {
                        # 真机实拍：自绘控件和弹出的下拉面板只有屏幕上才看得准。
                        # 分两拍：先弹下拉面板并等消息泵把重绘做完，再抓屏；
                        # 中间不能 Sleep，会把 UI 线程堵住导致弹层还没画完。
                        if ([int]$snd.Tag.Phase -eq 0) {
                            $snd.Tag.Phase = 1
                            try { $ff.TopMost = $true } catch { }
                            try { $ff.BringToFront(); $ff.Activate() } catch { }
                            [Scarlet.ScarletPump]::Drain()
                            $cb = $null
                            try { $cb = $ff.Tag['Combo'] } catch { }
                            if ($null -ne $cb) { $cb.ShowPopup() }
                            [Scarlet.ScarletPump]::Drain()
                            $snd.Interval = 500
                            $snd.Start()
                            return
                        }
                        [Scarlet.ScarletPump]::Drain()
                        $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen
                        $scr = New-Object System.Drawing.Bitmap $vs.Width, $vs.Height
                        $gg = [System.Drawing.Graphics]::FromImage($scr)
                        $gg.CopyFromScreen($vs.Left, $vs.Top, 0, 0, (New-Object System.Drawing.Size($vs.Width, $vs.Height)))
                        $gg.Dispose()
                        $scr.Save($sc, [System.Drawing.Imaging.ImageFormat]::Png)
                        $scr.Dispose()
                        try { $ff.TopMost = $false } catch { }
                    }
                    else {
                        $bmp = New-Object System.Drawing.Bitmap $ff.Width, $ff.Height
                        $ff.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle 0, 0, $ff.Width, $ff.Height))
                        $bmp.Save($pp, [System.Drawing.Imaging.ImageFormat]::Png)
                        $bmp.Dispose()
                    }
                } catch { }
                try { $ff.Close() } catch { }
            })
            $tm.Start()
        }
    }.GetNewClosure())

    $embedInWorkspace = $null -ne $script:MainWorkspace -and
        -not $script:MainWorkspace.IsDisposed -and $script:MainWorkspace.Visible
    if ($embedInWorkspace) {
        Set-EmbeddedBackButton $f $btnClose
        Show-AppPage $f $ownerForm
    } else {
        [void](Show-AppDialog $f $ownerForm -CenterInWorkspace)
    }
}

# ---- 某款作品页上到底有什么可下（本体 / 补丁 / 存档）：只列清单，不自动下载 ----
function Show-SubjectDownloads([string]$sid, [string]$name, $ownerForm = $null, [string]$shotPath = '') {
    $here = $script:RootDir
    if (-not $here) { $here = (Get-Location).Path }
    $finder = Join-Path $here 'patch_finder.py'
    $tsv = Join-Path $here 'subject_downloads.tsv'
    if (-not (Test-Path -LiteralPath $finder)) {
        Show-AppMessageBox("找不到 patch_finder.py：$finder", '提示') | Out-Null
        return
    }

    $enc0 = Get-ConsoleEncoding
    Set-ConsoleUtf8
    $raw = ''
    $rows = @()
    $fp = Get-CacheFingerprint @('sub', $sid)
    $cachedTsv = Get-QueryCache $fp
    if ($cachedTsv) {
        if (Test-Path -LiteralPath $cachedTsv) {
            $rows = @(Import-Csv -LiteralPath $cachedTsv -Delimiter "`t" -Encoding UTF8)
        }
    } else {
        try {
            $raw = Invoke-PatchPy @($finder, '--sub', $sid)
        } catch {
            $raw = $_.Exception.Message
        } finally {
            Restore-ConsoleEncoding $enc0
        }
        if (Test-Path -LiteralPath $tsv) {
            $rows = @(Import-Csv -LiteralPath $tsv -Delimiter "`t" -Encoding UTF8)
            Set-QueryCache $fp $tsv
        }
    }
    # 后端抓取失败时会回一行 error 状态（例如代理没通），别把它当成一条下载条目塞进列表
    $errRow = $null
    foreach ($r in $rows) {
        if (([string]$r.status) -like 'error:*') { $errRow = $r; break }
    }
    if ($null -ne $errRow) {
        $why = [string]$errRow.title
        if (-not $why) { $why = [string]$errRow.status }
        if ($shotPath) {
            Write-ConsoleLine ("[验收] 作品页抓取失败：" + $why)
            Write-DiagFile ("[验收] 作品页抓取失败 sid=" + $sid + " " + $why)
            return
        }
        Show-AppMessageBox("抓不到这款作品页的内容。`n`n" + $why, '看资源') | Out-Null
        return
    }
    if ($rows.Count -eq 0) {
        $first = ($raw -split "`n" | Where-Object { $_.Trim() -and $_ -notmatch '已载入登录态' } | Select-Object -First 1)
        $why = if ($first) { $first.Trim() } else { '没有结果' }
        # 验收模式不弹框：没有 owner 的模态框在宿主里会抛异常，验收进程直接退出、看不到原因
        if ($shotPath) {
            Write-ConsoleLine ("[验收] 该作品页没有可下载条目：" + $why)
            Write-DiagFile ("[验收] 作品页无条目 sid=" + $sid + " " + $why)
            return
        }
        Show-AppMessageBox("这款作品页上没有可下载条目。`n`n" + $why, '看资源') | Out-Null
        return
    }

    $f = New-Object System.Windows.Forms.Form
    $ttl = [string]$name
    if ($ttl.Length -gt 28) { $ttl = $ttl.Substring(0, 28) + '…' }
    $f.Text = if ($ttl) { '可下载的东西：' + $ttl } else { '可下载的东西' }
    $f.StartPosition = 'CenterParent'
    $f.Size = New-Object System.Drawing.Size(880, 480)
    $f.MinimumSize = New-Object System.Drawing.Size(700, 360)
    $f.BackColor = $C_PANEL
    $f.ForeColor = $C_INK
    $f.Font = New-Object System.Drawing.Font($F_MAIN, 9)
    $embedPage = Test-AppPageAvailable $shotPath

    $tip = New-Object System.Windows.Forms.Label
    $tip.Dock = 'Top'
    $tip.Height = 76
    $tip.Text = ("  {0}`n  2DFan 作品 sid {1} 下有 {2} 条。双击「打开下载页」看详情：" -f $ttl, $sid, $rows.Count) +
                "`n  多数是站内直链（存档 / 修正补丁，几 MB），页面上会写解压密码。"
    $tipBase = $tip.Text
    $tip.ForeColor = $C_GREY
    $tip.TextAlign = 'MiddleLeft'

    $lv = New-Object System.Windows.Forms.ListView
    $lv.Dock = 'Fill'
    $lv.View = 'Details'
    $lv.FullRowSelect = $true
    $lv.MultiSelect = $false
    $lv.HideSelection = $false
    $lv.BackColor = $C_LOG
    $lv.ForeColor = [System.Drawing.Color]::FromArgb(206, 202, 222)
    $lv.BorderStyle = 'None'
    foreach ($cc in @(@('类型', 90), @('大小', 90), @('日期', 100), @('标题', 520))) {
        [void]$lv.Columns.Add($cc[0], [int]$cc[1])
    }
    foreach ($r in $rows) {
        $it = New-Object System.Windows.Forms.ListViewItem([string]$r.typ)
        [void]$it.SubItems.Add([string]$r.size)
        [void]$it.SubItems.Add([string]$r.date)
        [void]$it.SubItems.Add([string]$r.title)
        $it.Tag = $r
        [void]$lv.Items.Add($it)
    }

    $bottom = New-Object System.Windows.Forms.Panel
    $bottom.Dock = 'Bottom'
    $bottom.Height = 50
    $bottom.BackColor = $C_PANEL

    # 关键词：作品名按「～」截断，论坛 / BT 站搜索命中率高得多
    $kw = ''
    if ($name) {
        $kw = (([string]$name) -split '～')[0].Trim()
        if (-not $kw) { $kw = ([string]$name).Trim() }
    } else {
        $kw = ([string]$rows[0].title)
        $kw = ($kw -split '～')[0].Trim()
    }

    $btnPage = New-Object System.Windows.Forms.Button
    $btnPage.Text = '打开下载页'
    $btnPage.SetBounds(10, 9, 140, 32)
    $btnPage.FlatStyle = 'Flat'
    $btnPage.FlatAppearance.BorderSize = 1
    $btnPage.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(104, 144, 200)
    $btnPage.BackColor = [System.Drawing.Color]::FromArgb(34, 74, 138)
    $btnPage.ForeColor = $C_INK
    $btnPage.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(62, 102, 166)
    $btnPage.Cursor = 'Hand'
    $btnPage.Add_Click({
        param($snd, $evt)
        if ($lv.SelectedItems.Count -eq 0) { return }
        $lnk = [string]$lv.SelectedItems[0].Tag.link
        if ($lnk) { Start-Process $lnk }
    }.GetNewClosure())

    # 原来的「GGBases 找本体」按钮已删除：它建好了却从没加进任何容器，
    # 是个用户永远点不到的死控件（连按钮位置都被后面几个按钮挤掉了）。
    # 后端入口不丢：patch_finder.py --gg 保持原样，改由 Invoke-GgBasesLookup 包一层，
    # 页面打开后在后台自动补一次本体检索，命中项照旧追加进同一个列表（见下方 $ggTimer）。

    # 本体在 2DFan 找不到时，把名字直接送到别站的搜索页（拼好词、点开自己看）
    $btnElse = New-Object System.Windows.Forms.Button
    $btnElse.Text = '去别站搜本体'
    $btnElse.SetBounds(306, 9, 140, 32)
    $btnElse.FlatStyle = 'Flat'
    $btnElse.FlatAppearance.BorderSize = 1
    $btnElse.FlatAppearance.BorderColor = $C_GOLD
    $btnElse.BackColor = [System.Drawing.Color]::FromArgb(120, 112, 160)
    $btnElse.ForeColor = $C_INK
    $btnElse.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(120, 112, 160)
    $btnElse.Cursor = 'Hand'

    if ($kw) {
        $kwq = [uri]::EscapeDataString($kw)
        $menu = New-Object System.Windows.Forms.ContextMenuStrip
        $menu.ShowImageMargin = $false
        foreach ($pair in @(
                @('南+ South-Plus', 'https://www.south-plus.net/search.php?keyword=' + $kwq),
                @('Anime-Sharing', 'https://www.anime-sharing.com/search/?q=' + $kwq),
                @('绯月 KF', 'https://bbs.kfpromax.com/search.php?keyword=' + $kwq),
                @('GGBases（本体站）', 'https://www.ggbases.com/search.so?title=' + $kwq),
                @('Nyaa（种子）', 'https://nyaa.si/?f=0&c=0_0&q=' + $kwq),
                @('Steam 商店', 'https://store.steampowered.com/search/?term=' + $kwq),
                @('DLsite（同人新作）', 'https://www.dlsite.com/maniax/fsr/=/keyword=' + $kwq + '/'),
                @('itch.io（独立同人）', 'https://itch.io/search?q=' + $kwq),
                @('Getchu（商业目录）', 'https://www.getchu.com/php/search.phtml?search_keyword=' + $kwq + '&genre=pc_soft&search=search'))) {
            $mi = New-Object System.Windows.Forms.ToolStripMenuItem($pair[0])
            $mi.Tag = $pair[1]
            $mi.Add_Click({
                param($snd2, $evt2)
                $u = [string]$snd2.Tag
                if ($u) { Start-Process $u }
            })
            [void]$menu.Items.Add($mi)
        }
        $btnElse.Add_Click({
            param($snd, $evt)
            $menu.Show($btnElse, 0, (-1 * $menu.PreferredSize.Height))
        }.GetNewClosure())
    } else {
        $btnElse.Enabled = $false
    }

    $btnShut = New-Object System.Windows.Forms.Button
    $btnShut.Text = if ($embedPage) { '返回' } else { '关闭' }
    $btnShut.SetBounds(454, 9, 100, 32)
    $btnShut.FlatStyle = 'Flat'
    $btnShut.FlatAppearance.BorderSize = 1
    $btnShut.FlatAppearance.BorderColor = $C_GREY
    $btnShut.BackColor = $C_LINE
    $btnShut.ForeColor = $C_INK
    $btnShut.FlatAppearance.MouseOverBackColor = $C_GREY
    $btnShut.Cursor = 'Hand'
    $btnShut.Add_Click({ $f.Close() }.GetNewClosure())

    $lv.Add_DoubleClick({
        param($snd, $evt)
        if ($lv.SelectedItems.Count -eq 0) { return }
        $lnk = [string]$lv.SelectedItems[0].Tag.link
        if ($lnk) { Start-Process $lnk }
    }.GetNewClosure())

    [void]$bottom.Controls.Add($btnPage)
    
    [void]$bottom.Controls.Add($btnElse)
    [void]$bottom.Controls.Add($btnShut)

    $f.Controls.Add($lv)
    $f.Controls.Add($bottom)
    $f.Controls.Add($tip)
    # 统一暗色主题滚动条：盖掉系统浅灰条，滚动行为不变
    Initialize-SecondaryPage $f '资源下载' 'DOWNLOAD SOURCES'
    # 主题滚动条要在列表被挪进新容器之后再挂
    [void](Add-ThemedScrollBar -ListView $lv)

    # GGBases 本体补查（替代已删除的那个死按钮）：页面一打开就在后台补一次本体检索，
    # 命中项追加进同一个列表，双击照旧打开条目页。
    # 闭包作用域独立，Timer 回调里按名字调不到外层脚本函数，
    # 所以先把函数体捕获进 $ggApi，再用 & $ggApi.Lookup 调（跟找游戏页一个套路）。
    $ggApi = @{ Lookup = ${function:Invoke-GgBasesLookup} }
    $ggTimer = New-Object System.Windows.Forms.Timer
    $ggTimer.Interval = 300
    $ggTimer.Tag = @{ List = $lv; Tip = $tip; TipBase = $tipBase; Kw = $kw; Api = $ggApi }
    $ggTimer.add_Tick({
        param($tsnd, $tevt)
        $tsnd.Stop()
        $ctx = $tsnd.Tag
        try {
            $lst = $ctx.List
            if ($null -eq $lst -or $lst.IsDisposed) { return }
            $rows2 = @(& $ctx.Api.Lookup $ctx.Kw)
            # 先清掉上一次的本体行，重新检索不会重复堆叠
            for ($i = $lst.Items.Count - 1; $i -ge 0; $i--) {
                if ([string]$lst.Items[$i].SubItems[0].Text -eq '本体·GGBases') { $lst.Items.RemoveAt($i) }
            }
            foreach ($r2 in $rows2) {
                $it2 = New-Object System.Windows.Forms.ListViewItem('本体·GGBases')
                [void]$it2.SubItems.Add([string]$r2.size)
                [void]$it2.SubItems.Add([string]$r2.date)
                [void]$it2.SubItems.Add([string]$r2.title)
                $it2.Tag = $r2
                [void]$lst.Items.Add($it2)
            }
            if ($rows2.Count -gt 0) {
                $ctx.Tip.Text = $ctx.TipBase + "`n  GGBases 找到 " + $rows2.Count + " 条本体（BT / 磁力）：双击打开条目页，页上点「磁力鏈結」。"
            }
        } catch { }
    })

    $f.add_Shown({
        param($snd, $evt)
        # 后台补 GGBases 本体：延迟启动，先让 2DFan 的条目和返回键立刻可见
        try { if ($null -ne $ggTimer) { $ggTimer.Start() } } catch { }
        if ($shotPath) {
            $tm = New-Object System.Windows.Forms.Timer
            $tm.Interval = 1200
            $tm.Tag = @{ Form = $f; Path = $shotPath }
            $tm.add_Tick({
                param($tsnd, $tevt)
                $tsnd.Stop()
                $ctx = $tsnd.Tag
                $ff = $ctx.Form
                $pp = $ctx.Path
                try {
                    $bmp = New-Object System.Drawing.Bitmap $ff.Width, $ff.Height
                    $ff.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle 0, 0, $ff.Width, $ff.Height))
                    $bmp.Save($pp, [System.Drawing.Imaging.ImageFormat]::Png)
                    $bmp.Dispose()
                } catch { }
                try { $ff.Close() } catch { }
            })
            $tm.Start()
        }
    })

    if ($embedPage) {
        Set-EmbeddedBackButton $f $btnShut
        Show-AppPage $f $ownerForm
    } else {
        [void](Show-AppDialog $f $ownerForm -CenterInWorkspace)
    }
}

# ---- 现成汉化补丁：多站检索 + 点选下载 ----
function Show-PatchDownload([string]$finder, [string]$ck, $item) {
    $id = [string]$item.SubItems[5].Text
    if (-not $id) {
        Show-AppMessageBox('这条不是 2DFan 站内条目。点「打开原链接」自己处理。', '提示') | Out-Null
        return
    }
    $a = @($finder)
    $a += @('--buy', $id)
    $enc0 = Get-ConsoleEncoding
    Set-ConsoleUtf8
    try {
        $o = Invoke-PatchPy $a
    } catch {
        $o = $_.Exception.Message
    } finally {
        Restore-ConsoleEncoding $enc0
    }
    Show-AppMessageBox($o, '下载结果') | Out-Null
}

function Show-PatchSearch([string]$gameName, [string]$gameDir, [string]$shotPath = '', [string]$shotScreen = '') {
    $here = $script:RootDir
    if (-not $here) { $here = (Get-Location).Path }
    $finder = Join-Path $here 'patch_finder.py'
    $tsv = Join-Path $here 'patch_candidates.tsv'
    if (-not (Test-Path -LiteralPath $finder)) {
        Show-AppMessageBox("找不到 patch_finder.py：$finder", '提示') | Out-Null
        return
    }

    $enc0 = Get-ConsoleEncoding
    Set-ConsoleUtf8
    $raw = ''
    $rows = @()
    $fp = Get-CacheFingerprint @('patch', $gameName)
    $cachedTsv = Get-QueryCache $fp
    if ($cachedTsv) {
        if (Test-Path -LiteralPath $cachedTsv) {
            $rows = @(Import-Csv -LiteralPath $cachedTsv -Delimiter "`t" -Encoding UTF8)
        }
    } else {
        try {
            $a = @($finder)
            $a += $gameName
            Set-FbHint $script:gameForm ('  正在多站检索补丁：' + $gameName + ' …') $true $C_GOLD
            [Scarlet.ScarletPump]::Drain()
            $raw = Invoke-PatchPy $a
        } catch {
            $raw = $_.Exception.Message
        } finally {
            Restore-ConsoleEncoding $enc0
        }
        if (Test-Path -LiteralPath $tsv) {
            $rows = @(Import-Csv -LiteralPath $tsv -Delimiter "`t" -Encoding UTF8)
            Set-QueryCache $fp $tsv
        }
    }
    if ($rows.Count -eq 0) {
        Show-AppMessageBox("没有检索到结果。`n`n$raw", '检索结果') | Out-Null
        return
    }

    $f = New-Object System.Windows.Forms.Form
    $f.Text = '现成汉化补丁：' + $gameName
    $f.StartPosition = 'CenterParent'
    $f.Size = New-Object System.Drawing.Size(1020, 560)
    $f.MinimumSize = New-Object System.Drawing.Size(1000, 420)
    $f.BackColor = $C_PANEL
    $f.ForeColor = $C_INK
    $f.Font = New-Object System.Drawing.Font($F_MAIN, 9)
    $embedPage = Test-AppPageAvailable

    $tip = New-Object System.Windows.Forms.Label
    $tip.Dock = 'Top'
    $tip.Height = 46
    $tip.Text = "  补丁搜索：$gameName`n  双击 2DFan 条目直接下载到 补丁下载\ ；AS / 绯月的条目是帖子，点「打开原链接」看里面的网盘。"
    $tip.ForeColor = $C_GREY
    $tip.TextAlign = 'MiddleLeft'

    $lvp = New-Object System.Windows.Forms.ListView
    $lvp.Dock = 'Fill'
    $lvp.View = 'Details'
    $lvp.FullRowSelect = $true
    $lvp.MultiSelect = $false
    $lvp.HideSelection = $false
    $lvp.BackColor = $C_LOG
    $lvp.ForeColor = [System.Drawing.Color]::FromArgb(206, 202, 222)
    $lvp.BorderStyle = 'None'
    # 列宽合计要比窗口窄出滚动条的宽度，否则最后一列（id）会被竖滚动条压掉
    foreach ($cc in @(@('站点', 150), @('类型', 90), @('大小', 80), @('状态', 150), @('标题', 430), @('id', 70))) {
        [void]$lvp.Columns.Add($cc[0], [int]$cc[1])
    }
    foreach ($r in $rows) {
        $id = ''
        if (([string]$r.link) -match '/downloads/(\d+)') { $id = $Matches[1] }
        $item = New-Object System.Windows.Forms.ListViewItem([string]$r.site)
        [void]$item.SubItems.Add([string]$r.typ)
        [void]$item.SubItems.Add([string]$r.size)
        [void]$item.SubItems.Add([string]$r.status)
        [void]$item.SubItems.Add([string]$r.title)
        [void]$item.SubItems.Add($id)
        $item.Tag = $r
        [void]$lvp.Items.Add($item)
    }

    $bottom = New-Object System.Windows.Forms.Panel
    $bottom.Dock = 'Bottom'
    $bottom.Height = 52
    $bottom.BackColor = $C_PANEL

    $mkBtn = {
        param([string]$t, [int]$x, [int]$w, [int]$r = 38, [int]$g = 38, [int]$b = 48)
        $btn = New-Object System.Windows.Forms.Button
        $btn.Text = $t
        $btn.Width = $w
        $btn.Height = 32
        $btn.Left = $x
        $btn.Top = 9
        $btn.BackColor = [System.Drawing.Color]::FromArgb($r, $g, $b)
        $btn.ForeColor = $C_INK
        $btn.FlatStyle = 'Flat'
        $btn.FlatAppearance.BorderSize = 1
        $btn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(
            [Math]::Min(255, $r + 70), [Math]::Min(255, $g + 70), [Math]::Min(255, $b + 70))
        $btn.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(
            [Math]::Min(255, $r + 28), [Math]::Min(255, $g + 28), [Math]::Min(255, $b + 28))
        $btn.FlatAppearance.MouseDownBackColor = [System.Drawing.Color]::FromArgb(
            [Math]::Max(0, $r - 18), [Math]::Max(0, $g - 18), [Math]::Max(0, $b - 18))
        $btn.Cursor = 'Hand'
        return $btn
    }

    # 每个按钮一个色号：主操作猩红 / 次操作蓝 / 目录青 / 装包紫 / 推荐绿 / 关闭灰
    $btnDl = & $mkBtn '下载选中（2DFan · 0积分）' 8 200 168 30 44
    $btnDl.Add_Click({
        if ($lvp.SelectedItems.Count -eq 0) { return }
        $it = $lvp.SelectedItems[0]
        if (-not $it.SubItems[5].Text) {
            if ($it.Tag.link) { Start-Process ([string]$it.Tag.link) }
            return
        }
        Show-PatchDownload $finder $ck $it
    }.GetNewClosure())

    $btnOpen = & $mkBtn '打开原链接' 216 112 34 74 138
    $btnOpen.Add_Click({
        if ($lvp.SelectedItems.Count -eq 0) { return }
        $r = $lvp.SelectedItems[0].Tag
        if ($r.link) { Start-Process ([string]$r.link) }
    }.GetNewClosure())

    $btnDir = & $mkBtn '打开补丁下载目录' 336 142 24 92 100
    $btnDir.Add_Click({
        $d = Join-Path $here '补丁下载'
        if (Test-Path -LiteralPath $d) { Start-Process explorer.exe -ArgumentList $d }
    }.GetNewClosure())

    $btnDeploy = & $mkBtn '装补丁（选包+认游戏）' 486 200 96 56 140
    $btnDeploy.Add_Click({
        # 传上层目录：让弹窗能在同级游戏里按“包属于哪个游戏”自动找目标
        $seed = Split-Path -Parent $gameDir
        if (-not $seed) { $seed = $gameDir }
        Invoke-DeployPatch $seed $f
    }.GetNewClosure())

    $btnCloseText = if ($embedPage) { '返回' } else { '关闭' }
    $btnClose = & $mkBtn $btnCloseText 694 110 58 58 68
    $btnClose.Add_Click({ $f.Close() }.GetNewClosure())

    [void]$bottom.Controls.Add($btnDl)
    [void]$bottom.Controls.Add($btnOpen)
    [void]$bottom.Controls.Add($btnDir)
    [void]$bottom.Controls.Add($btnDeploy)
    [void]$bottom.Controls.Add($btnClose)

    $lvp.Add_DoubleClick({
        if ($lvp.SelectedItems.Count -gt 0) {
            $it = $lvp.SelectedItems[0]
            if ($it.SubItems[5].Text) { Show-PatchDownload $finder $ck $it }
            elseif ($it.Tag.link) { Start-Process ([string]$it.Tag.link) }
        }
    }.GetNewClosure())

    [void]$f.Controls.Add($lvp)
    [void]$f.Controls.Add($tip)
    [void]$f.Controls.Add($bottom)
    # 统一暗色主题滚动条：盖掉系统浅灰条，滚动行为不变
    Initialize-SecondaryPage $f '补丁搜索' 'PATCH SEARCH'
    # 主题滚动条要在列表被挪进新容器之后再挂
    [void](Add-ThemedScrollBar -ListView $lvp)
    # 验收用：画成 PNG 再自关（-ShotPatch）
    if ($shotPath -or $shotScreen) {
        $f.add_Shown({
            $tm = New-Object System.Windows.Forms.Timer
            $tm.Tag = @{ Form = $f; Path = $shotPath; Screen = $shotScreen }
            $tm.Interval = 600
            $tm.add_Tick({
                param($snd, $evt)
                $snd.Stop()
                $ff = $snd.Tag.Form
                $pp = $snd.Tag.Path
                $sc = $snd.Tag.Screen
                # 注意：这里不能调 Write-ConsoleLine —— Timer 闭包在独立模块作用域里，
                # 按名字找不到外层脚本函数，会抛 CommandNotFoundException，
                # 后面 $ff.Close() 就执行不到，验收进程会一直挂着不退。
                try {
                    if ($sc) {
                        # 真机实拍：系统 ListView 的原生滚动条属于非客户区，
                        # DrawToBitmap 抓不准，只有屏幕上才看得准
                        $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen
                        $scr = New-Object System.Drawing.Bitmap $vs.Width, $vs.Height
                        $gg = [System.Drawing.Graphics]::FromImage($scr)
                        $gg.CopyFromScreen($vs.Left, $vs.Top, 0, 0, (New-Object System.Drawing.Size($vs.Width, $vs.Height)))
                        $gg.Dispose()
                        $scr.Save($sc, [System.Drawing.Imaging.ImageFormat]::Png)
                        $scr.Dispose()
                    }
                    else {
                        $bmp = New-Object System.Drawing.Bitmap $ff.Width, $ff.Height
                        $ff.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle 0, 0, $ff.Width, $ff.Height))
                        $bmp.Save($pp, [System.Drawing.Imaging.ImageFormat]::Png)
                        $bmp.Dispose()
                    }
                } catch { }
                try { $ff.Close() } catch { }
            })
            $tm.Start()
        }.GetNewClosure())
    }
    if ($embedPage) {
        Set-EmbeddedBackButton $f $btnClose
        Show-AppPage $f
    } else {
        [void](Show-AppDialog $f -CenterInWorkspace)
    }
}

function Show-Compare([string]$title, [string]$engine, $orig, $trans, [string]$srcFile, [string]$shotPath = '') {
    $hit = 0; $miss = 0; $extra = 0
    foreach ($k in $orig.Keys) {
        if ($trans.Contains($k) -and ([string]$trans[$k]).Trim().Length -gt 0) { $hit++ } else { $miss++ }
    }
    foreach ($k in $trans.Keys) { if (-not $orig.Contains($k)) { $extra++ } }

    $f = New-Object System.Windows.Forms.Form
    $f.Text = "原文 / 译文对照 — $title"
    $f.ClientSize = New-Object System.Drawing.Size(1080, 680)
    $f.StartPosition = 'CenterParent'
    $f.BackColor = $C_BG
    $f.ForeColor = $C_INK
    $f.Font = New-Object System.Drawing.Font($F_MAIN, 9)
    $embedPage = Test-AppPageAvailable

    # 统一页头要占 58px；这一页用的是绝对定位，控件统一往下挪这一段
    $headerH = 58
    # 位置/尺寸先算成变量再传给 New-Object：
    # New-Object 的参数是「命令参数模式」，里面的 + 不会被当成运算符，
    # New-Object System.Drawing.Point(12, 12 + $headerH) 会被拆成 3 个参数
    # （12 / 12 / 58），直接抛「找不到 Point 的重载，参数计数为 3」。
    $statY = 12 + $headerH
    $slotY = 5 + $headerH
    $lvY = 38 + $headerH
    $lvH = 584 - $headerH

    $stat = New-Object System.Windows.Forms.Label
    $stat.Text = ("{0} ｜ {1} ｜ 原文 {2} 条 · 命中 {3} · 缺失 {4} · 译文多余 {5}" -f $title, $engine, $orig.Count, $hit, $miss, $extra)
    $stat.Location = New-Object System.Drawing.Point(12, $statY)
    $stat.Size = New-Object System.Drawing.Size(620, 22)
    if ($orig.Count -eq 0) { $stat.Text = "$engine ｜ 没抽到文本：这个包可能不是标准 MV / MZ 结构（文本在插件或加密包里）" }
    $stat.ForeColor = $C_GOLD
    $f.Controls.Add($stat)

    # 底部操作条：返回键与其他二级页统一放在右下角。
    $bottomBar = New-Object System.Windows.Forms.Panel
    $bottomBar.Dock = [System.Windows.Forms.DockStyle]::Bottom
    $bottomBar.Height = 50
    $bottomBar.BackColor = $C_BG
    # 定位铁律：操作条必须先挂到窗体，再往里放子控件。
    # Dock=Bottom 的 Panel 在加入父容器前宽度是默认 200，加入后才被拉到窗体宽 1080；
    # 子控件若在「父宽还是 200」时就入容器并带 Anchor='Top,Right'，
    # Anchor 基准会记成 200-(X+宽)，等父宽变成 1080 再重算，
    # X 就被推到 1080-200+966=1846 —— 客户区只有 1080 宽，按钮直接跑到屏幕外看不见。
    [void]$f.Controls.Add($bottomBar)

    $btnCompareBack = New-Object System.Windows.Forms.Button
    $btnCompareBack.Text = if ($embedPage) { '返回主菜单' } else { '关闭' }
    $btnCompareBack.Location = New-Object System.Drawing.Point(966, 9)
    $btnCompareBack.Size = New-Object System.Drawing.Size(96, 32)
    $btnCompareBack.Anchor = 'Top,Right'
    $btnCompareBack.FlatStyle = 'Flat'
    $btnCompareBack.FlatAppearance.BorderSize = 1
    $btnCompareBack.BackColor = $C_LINE
    $btnCompareBack.ForeColor = $C_INK
    $btnCompareBack.Cursor = 'Hand'
    $btnCompareBack.Add_Click({ $f.Close() }.GetNewClosure())
    [void]$bottomBar.Controls.Add($btnCompareBack)

    $slot2 = New-Object System.Windows.Forms.Panel
    $slot2.Location = New-Object System.Drawing.Point(636, $slotY)
    $slot2.Size = New-Object System.Drawing.Size(320, 32)
    $slot2.Anchor = 'Top,Right'
    $slot2.BackColor = $C_PANEL
    $slot2.add_Paint({
        param($s, $e)
        $gph = $e.Graphics
        $r = $s.ClientRectangle
        $pen = New-Object System.Drawing.Pen ($C_LINE), 1
        $gph.DrawRectangle($pen, 0, 0, $r.Width - 1, $r.Height - 1)
        $pen.Dispose()
        $gold = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(120, $C_GOLD.R, $C_GOLD.G, $C_GOLD.B))
        $gph.FillRectangle($gold, 0, $r.Height - 2, $r.Width, 2)
        $gold.Dispose()
    })
    $f.Controls.Add($slot2)

    $box2 = New-Object System.Windows.Forms.TextBox
    $box2.Location = New-Object System.Drawing.Point(12, 6)
    $box2.Size = New-Object System.Drawing.Size(296, 20)
    $box2.BackColor = $C_PANEL
    $box2.ForeColor = $C_INK
    $box2.BorderStyle = 'None'
    $slot2.Controls.Add($box2)

    $lv2 = New-Object System.Windows.Forms.ListView
    $lv2.Location = New-Object System.Drawing.Point(12, $lvY)
    $lv2.Size = New-Object System.Drawing.Size(1056, $lvH)
    $lv2.Anchor = 'Top,Bottom,Left,Right'
    $lv2.View = 'Details'
    $lv2.FullRowSelect = $true
    $lv2.MultiSelect = $false
    $lv2.HideSelection = $false
    $lv2.ShowItemToolTips = $true
    $lv2.BorderStyle = 'None'
    $lv2.BackColor = $C_LOG
    $lv2.ForeColor = $C_GREY
    # 列宽按列表宽度对半分：原来写死 520 / 512，窗口一改宽右边就空一大块。
    # 总宽必须小于列表客户区：客户区已经把竖滚动条那 21px 扣掉了，
    # 列宽再按窗体宽算就会撑出客户区，列表底部会冒出系统原生横条。
    $colTotal = $f.ClientSize.Width - 24 - 21 - 2
    $colOrig = [int]($colTotal * 0.5)
    [void]$lv2.Columns.Add("原文", $colOrig)
    [void]$lv2.Columns.Add("译文", $colTotal - $colOrig)
    $f.Controls.Add($lv2)

    $src = New-Object System.Windows.Forms.Label
    $src.Text = "译文来源：" + $srcFile
    $src.Location = New-Object System.Drawing.Point(18, 15)
    $src.Size = New-Object System.Drawing.Size(430, 22)
    $src.Anchor = 'Top,Left'
    $src.AutoEllipsis = $true
    $src.ForeColor = $C_GREY
    [void]$bottomBar.Controls.Add($src)

    # 结果播报位：筛选的进度与结果统一走反馈层 Set-FbHint，不再各写各的提示
    $cmpHint = New-Object System.Windows.Forms.Label
    $cmpHint.Location = New-Object System.Drawing.Point(462, 15)
    $cmpHint.Size = New-Object System.Drawing.Size(488, 22)
    $cmpHint.Anchor = 'Top,Right'
    $cmpHint.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $cmpHint.ForeColor = $C_GREY
    $cmpHint.Text = '输入关键词可筛选；留空看全部'
    [void]$bottomBar.Controls.Add($cmpHint)

    # 数据和控件都挂在窗体 Tag 上，事件回调里用 $s.FindForm() 取，不依赖闭包
    $f.Tag = @{
        Orig = $orig; Trans = $trans; List = $lv2; Ph = '搜索原文 / 译文'
        # 反馈层状态：Hint = 结果播报位（这一页没有 hero 进度位，Prog 留空）
        Hint = $cmpHint
        FbMode = ''; FbBusy = $false; FbHold = $false
    }

    # 窗口拉宽拉窄时按列表客户区宽度重排两列，别让右边空一大块。
    # 客户区宽度已经把竖滚动条扣掉了，所以这里不用再减 21；
    # 但要留 2px 余量，否则列宽刚好等于客户区，列表底部会冒出系统原生横条。
    $f.add_Resize({
        param($s, $e)
        $fm = $s.FindForm()
        if ($null -eq $fm -or $null -eq $fm.Tag -or $null -eq $fm.Tag.List) { return }
        $lst = [System.Windows.Forms.ListView]$fm.Tag.List
        try {
            $w = $lst.ClientSize.Width - 2
            if ($w -le 40 -or $lst.Columns.Count -lt 2) { return }
            $a = [int]($w * 0.5)
            $lst.Columns[0].Width = $a
            $lst.Columns[1].Width = [Math]::Max(40, $w - $a)
        } catch { }
    })
    Update-CompareList $f ''
    $box2.Text = $f.Tag.Ph
    $box2.ForeColor = $C_GREY
    $box2.add_Enter({ param($s, $e) $fm = $s.FindForm(); if ($null -ne $fm -and $s.Text -eq $fm.Tag.Ph) { $s.Text = ''; $s.ForeColor = $C_INK } })
    $box2.add_Leave({ param($s, $e) $fm = $s.FindForm(); if ($null -ne $fm -and $s.Text.Trim().Length -eq 0) { $s.Text = $fm.Tag.Ph; $s.ForeColor = $C_GREY } })
    $box2.add_TextChanged({
        param($s, $e)
        $fm = $s.FindForm()
        if ($null -eq $fm) { return }
        if ($s.Text -eq $fm.Tag.Ph) { return }
        # 筛选走反馈层：运行态提示 + 结束播报命中条数
        Start-FbRun $fm 'cmp' '' ("筛选中 · " + $s.Text)
        Update-CompareList $fm $s.Text
        Stop-FbRun $fm '' ("匹配 {0} 条 / 原文 {1} 条" -f $fm.Tag.List.Items.Count, $fm.Tag.Orig.Count) $true
    })
    # 统一页头 + 暗色列表 + 主题按钮：跟找游戏 / 资源下载 / 补丁搜索三页对齐版式
    Initialize-SecondaryPage $f '译文对照' 'TEXT COMPARE'
    # 放在 Initialize-SecondaryPage 之后：格式化会把列表挪位置/换容器，滚动条得按新位置挂
    [void](Add-ThemedScrollBar -ListView $lv2)
    # Initialize-SecondaryPage 会把输入框统一改成带边框样式，这里恢复这一页自己的无边框搜索框
    $box2.BorderStyle = [System.Windows.Forms.BorderStyle]::None
    $box2.ForeColor = $C_GREY
    # 首帧按列表真实客户区重排一次两列：
    # 初始化时列表还没创建句柄，客户区宽度拿不到，只能先按窗体宽估；
    # 布局完成后客户区才是准数（已扣掉竖滚动条），这时再排一次才不会出现原生横条。
    $f.add_Shown({
        param($s, $e)
        $fm = $s.FindForm()
        if ($null -eq $fm -or $null -eq $fm.Tag -or $null -eq $fm.Tag.List) { return }
        $lst = [System.Windows.Forms.ListView]$fm.Tag.List
        try {
            $w = $lst.ClientSize.Width - 2
            if ($w -le 40 -or $lst.Columns.Count -lt 2) { return }
            $a = [int]($w * 0.5)
            $lst.Columns[0].Width = $a
            $lst.Columns[1].Width = [Math]::Max(40, $w - $a)
        } catch { }
    })
    # 验收用：画成 PNG 再自关（-ShotCompare）
    if ($shotPath) {
        $f.add_Shown({
            $tm = New-Object System.Windows.Forms.Timer
            $tm.Tag = @{ Form = $f; Path = $shotPath }
            $tm.Interval = 600
            $tm.add_Tick({
                param($snd, $evt)
                $snd.Stop()
                $ff = $snd.Tag.Form
                $pp = $snd.Tag.Path
                # 注意：这里不能调 Write-ConsoleLine —— Timer 闭包在独立模块作用域里，
                # 按名字找不到外层脚本函数，会抛 CommandNotFoundException，
                # 后面 $ff.Close() 就执行不到，验收进程会一直挂着不退。
                try {
                    $bmp = New-Object System.Drawing.Bitmap $ff.Width, $ff.Height
                    $ff.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle 0, 0, $ff.Width, $ff.Height))
                    $bmp.Save($pp, [System.Drawing.Imaging.ImageFormat]::Png)
                    $bmp.Dispose()
                } catch { }
                try { $ff.Close() } catch { }
            })
            $tm.Start()
        }.GetNewClosure())
    }
    if ($embedPage) {
        Set-EmbeddedBackButton $f $btnCompareBack
        Show-AppPage $f
    } elseif ($shotPath) {
        # 验收：必须走模态。Modeless 用的是 Show()，立刻返回，验收代码随即 Dispose + return，
        # 进程先退出就来不及等 Timer 截图（译文对照页以前就是这样的）。
        [void](Show-AppDialog $f -CenterInWorkspace)
    } else {
        [void](Show-AppDialog $f -CenterInWorkspace -Modeless)
    }
    # 别让搜索框抢初始焦点，否则占位提示会被 Enter 事件立刻清掉，看着像个空框
    $f.ActiveControl = $lv2
    $f.BringToFront()
}

# ---- 游戏列表：读清单，双击直接开游戏（沿用旧逻辑，只换配色）----
$btnGames.add_Click({
    if ($script:gameForm -and -not $script:gameForm.IsDisposed) {
        try {
            if ($script:gameForm.Parent -ne $null) { $script:gameForm.BringToFront() }
            else { $script:gameForm.Activate() }
        } catch { }
        return
    }
    $glOpen = [System.Diagnostics.Stopwatch]::StartNew()
    Start-UiHeartbeat 50
    Write-GameListTrace 'OPEN begin'
    $mf = Join-Path $OutDir '主程序清单_最新.json'
    if (-not (Test-Path -LiteralPath $mf)) {
        Show-AppMessageBox("还没有主程序清单。`n`n先点「④ 启动测试」跑一次预演（只挑主程序、不启动，约 10 秒），再来打开游戏列表。", "提示") | Out-Null
        Stop-UiHeartbeat 'no-manifest'
        return
    }
    # 注意：PowerShell 5.1 的 ConvertFrom-Json 不会把顶层数组拆成多个对象，
    # 用 @() 包起来反而只剩 1 个元素（整个数组），所以这里分开判类型
    $rows = Get-Content -LiteralPath $mf -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($null -eq $rows) { $rows = @() }
    elseif ($rows -isnot [System.Array]) { $rows = @($rows) }
    Write-GameListTrace ('manifest-ms=' + $glOpen.ElapsedMilliseconds + ' rows=' + $rows.Count)

    $g = New-Object System.Windows.Forms.Form
    $g.Text = "游戏清单"
    $g.ClientSize = New-Object System.Drawing.Size(1040, 680)
    $g.StartPosition = "CenterParent"
    $g.TopMost = $false
    $g.ShowInTaskbar = $true
    $g.Font = New-Object System.Drawing.Font($F_MAIN, 9)
    $g.BackColor = $C_BG
    $g.ForeColor = $C_INK
    try { $g.GetType().GetProperty('DoubleBuffered', [System.Reflection.BindingFlags]'Instance,NonPublic').SetValue($g, $true, $null) } catch { }

    # ---- 顶部 GAME LIBRARY 标题卡：与主界面游戏库卡同一套深紫渐变/金线/霓虹竖条 ----
    $hero = New-Object System.Windows.Forms.Panel
    $hero.SetBounds(18, 14, 1004, 76)
    $hero.Anchor = "Top,Left,Right"
    $hero.BackColor = $C_BG
    $hero.add_Paint({
        param($s, $e)
        try {
            $hg = $e.Graphics
            $hr = New-Object System.Drawing.Rectangle(0, 0, $s.Width, $s.Height)
            $cTop = [System.Drawing.Color]::FromArgb(58, 45, 62)
            $cMid = [System.Drawing.Color]::FromArgb(40, 29, 44)
            $cBot = [System.Drawing.Color]::FromArgb(33, 24, 36)
            $hBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush($hr, $cMid, $cBot, [System.Drawing.Drawing2D.LinearGradientMode]::Vertical)
            $blend = New-Object System.Drawing.Drawing2D.ColorBlend(3)
            $blend.Colors = @($cTop, $cMid, $cBot)
            $blend.Positions = @(0.0, 0.55, 1.0)
            $hBrush.InterpolationColors = $blend
            $hg.FillRectangle($hBrush, $hr)
            $hBrush.Dispose()

            $hiPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(170, 255, 243, 226), 1)
            $hg.DrawLine($hiPen, 8, 1, $s.Width - 28, 1)
            $hiPen.Dispose()
            $edgePen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(150, 92, 70, 94), 1)
            $hg.DrawRectangle($edgePen, 0, 0, $s.Width - 1, $s.Height - 1)
            $edgePen.Dispose()
            $neonBrush = New-Object System.Drawing.SolidBrush($C_NEON)
            $hg.FillRectangle($neonBrush, 0, 12, 3, $s.Height - 24)
            $neonBrush.Dispose()
        } catch { }
    })
    $g.Controls.Add($hero)

    $kicker = New-Object System.Windows.Forms.Label
    $kicker.Text = "GAME LIBRARY"
    $kicker.Location = New-Object System.Drawing.Point(20, 8)
    $kicker.AutoSize = $true
    $kicker.BackColor = [System.Drawing.Color]::Transparent
    $kicker.ForeColor = $C_GOLD
    $kicker.Font = New-Object System.Drawing.Font($F_NUM, 8)
    $hero.Controls.Add($kicker)

    $ttl = New-Object System.Windows.Forms.Label
    $ttl.Text = "游戏清单"
    $ttl.Location = New-Object System.Drawing.Point(19, 22)
    $ttl.AutoSize = $true
    $ttl.BackColor = [System.Drawing.Color]::Transparent
    $hfam = $(if ($null -ne $script:FamHeavy) { $script:FamHeavy } else { $F_MAIN })
    $ttl.Font = New-Object System.Drawing.Font($hfam, 14, [System.Drawing.FontStyle]::Bold)
    $ttl.ForeColor = $C_WHITE
    $hero.Controls.Add($ttl)

    # 图例用三个色点标签，比一串灰字好认
    $lg1 = New-Object System.Windows.Forms.Label
    $lg1.Text = "● 待翻译"
    $lg1.Location = New-Object System.Drawing.Point(132, 31)
    $lg1.AutoSize = $true
    $lg1.BackColor = [System.Drawing.Color]::Transparent
    $lg1.ForeColor = $C_GOLD
    $hero.Controls.Add($lg1)

    $lg2 = New-Object System.Windows.Forms.Label
    $lg2.Text = "● 已是中文"
    $lg2.Location = New-Object System.Drawing.Point(228, 31)
    $lg2.AutoSize = $true
    $lg2.BackColor = [System.Drawing.Color]::Transparent
    $lg2.ForeColor = $C_NEON2
    $hero.Controls.Add($lg2)

    $lg3 = New-Object System.Windows.Forms.Label
    $lg3.Text = "● 抽不了"
    $lg3.Location = New-Object System.Drawing.Point(344, 31)
    $lg3.AutoSize = $true
    $lg3.BackColor = [System.Drawing.Color]::Transparent
    $lg3.ForeColor = $C_GREY
    $hero.Controls.Add($lg3)

    $lblProg = New-Object System.Windows.Forms.Label
    $lblProg.Location = New-Object System.Drawing.Point(132, 52)
    $lblProg.Size = New-Object System.Drawing.Size(470, 18)
    $lblProg.TextAlign = "MiddleLeft"
    $lblProg.BackColor = [System.Drawing.Color]::Transparent
    $lblProg.ForeColor = $C_GREY
    $hero.Controls.Add($lblProg)

    $btnClean = New-Object Scarlet.BevelButton
    $btnClean.TextMain = "清理失效"
    $btnClean.Icon = [Scarlet.BtnIcon]::Clean
    $btnClean.Face = $C_DARK_BTN
    $btnClean.Accent = [System.Drawing.Color]::FromArgb(158, 40, 48)
    $btnClean.Ink = [System.Drawing.Color]::FromArgb(226, 158, 164)
    $btnClean.SubInk = $C_GREY
    $btnClean.SmallNotch = $true
    $btnClean.Size = New-Object System.Drawing.Size(104, 34)
    $btnClean.Location = New-Object System.Drawing.Point(656, 21)
    $btnClean.Anchor = "Top,Right"
    $hero.Controls.Add($btnClean)

    $btnScan = New-Object Scarlet.BevelButton
    $btnScan.TextMain = "一键体检"
    # 图标必须和「清理失效」区分开：清理画垃圾桶，体检画清单，否则一个删除样式的图标会让人不敢点
    $btnScan.Icon = [Scarlet.BtnIcon]::List
    $btnScan.Face = $C_DARK_BTN
    $btnScan.Accent = $C_GOLD
    $btnScan.Ink = $C_GOLD
    $btnScan.SubInk = $C_GREY
    $btnScan.SmallNotch = $true
    $btnScan.Size = New-Object System.Drawing.Size(104, 34)
    $btnScan.Location = New-Object System.Drawing.Point(770, 21)
    $btnScan.Anchor = "Top,Right"
    $hero.Controls.Add($btnScan)

    # 查补丁：只问 2DFan「这个游戏有没有现成的汉化/翻译补丁」，比多站全检快得多
    $btnPatch = New-Object Scarlet.BevelButton
    $btnPatch.TextMain = "查补丁"
    $btnPatch.Icon = [Scarlet.BtnIcon]::Folder
    $btnPatch.Face = $C_DARK_BTN
    $btnPatch.Accent = [System.Drawing.Color]::FromArgb(24, 92, 100)
    $btnPatch.Ink = [System.Drawing.Color]::FromArgb(150, 216, 208)
    $btnPatch.SubInk = $C_GREY
    $btnPatch.SmallNotch = $true
    $btnPatch.Size = New-Object System.Drawing.Size(104, 34)
    $btnPatch.Location = New-Object System.Drawing.Point(884, 21)
    $btnPatch.Anchor = "Top,Right"
    $hero.Controls.Add($btnPatch)

    # ---- 分段筛选：点一下只看这一类，数字由 Update-Chips 实时刷新 ----
    $chipNames = @('全部', '待翻译', '已汉化', '未检测', '抽不了')
    $chips = @{}
    $cx = 18
    foreach ($cn in $chipNames) {
        $chip = New-Object System.Windows.Forms.Label
        $chip.Text = "$cn 0"
        $chip.Size = New-Object System.Drawing.Size(102, 28)
        $chip.TextAlign = "MiddleCenter"
        $chip.Font = New-Object System.Drawing.Font($F_MAIN, 8.75)
        $chip.BackColor = $C_DARK_BTN
        $chip.ForeColor = $C_GREY
        $chip.Location = New-Object System.Drawing.Point($cx, 100)
        $chip.Cursor = "Hand"
        $chip.Tag = $cn
        $chip.add_Paint({
            param($s, $e)
            try {
                $cf = $s.FindForm()
                $active = ($null -ne $cf -and $null -ne $cf.Tag -and [string]$cf.Tag.Filter -eq [string]$s.Tag)
                $cp = if ($active) {
                    New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(150, $C_GOLD.R, $C_GOLD.G, $C_GOLD.B), 1)
                } else {
                    New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(72, $C_LINE.R, $C_LINE.G, $C_LINE.B), 1)
                }
                $e.Graphics.DrawRectangle($cp, 0, 0, $s.Width - 1, $s.Height - 1)
                $cp.Dispose()
                if ($active) {
                    $ub = New-Object System.Drawing.SolidBrush($C_GOLD)
                    $e.Graphics.FillRectangle($ub, 10, $s.Height - 2, $s.Width - 20, 2)
                    $ub.Dispose()
                }
            } catch { }
        })
        $chip.add_Click({
            param($s, $e)
            $f = $s.FindForm()
            if ($null -eq $f) { return }
            $f.Tag.Filter = [string]$s.Tag
            # 用户主动切标签 = 交还提示行，让结果播报不会一直霸着底部
            Release-FbHold $f
            Update-GameList $f ''
        })
        $g.Controls.Add($chip)
        $chips[$cn] = $chip
        $cx += 110
    }

    # ---- 搜索槽：1px 暗边 + 底部低透明金线 ----
    $slot1 = New-Object System.Windows.Forms.Panel
    $slot1.Location = New-Object System.Drawing.Point(18, 138)
    $slot1.Size = New-Object System.Drawing.Size(1004, 32)
    $slot1.Anchor = "Top,Left,Right"
    $slot1.BackColor = $C_PANEL
    $slot1.add_Paint({
        param($s, $e)
        $gph = $e.Graphics
        $r = $s.ClientRectangle
        $pen = New-Object System.Drawing.Pen ($C_LINE), 1
        $gph.DrawRectangle($pen, 0, 0, $r.Width - 1, $r.Height - 1)
        $pen.Dispose()
        $gold = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(96, $C_GOLD.R, $C_GOLD.G, $C_GOLD.B))
        $gph.FillRectangle($gold, 0, $r.Height - 2, $r.Width, 2)
        $gold.Dispose()
        # 放大镜手绘（圆 + 斜柄），不依赖字体里的特殊符号
        $mp = New-Object System.Drawing.Pen ($C_GREY), 1.4
        $gph.DrawEllipse($mp, 12, 10, 9, 9)
        $gph.DrawLine($mp, 19, 18, 24, 23)
        $mp.Dispose()
    })
    $g.Controls.Add($slot1)

    $box = New-Object System.Windows.Forms.TextBox
    $box.Location = New-Object System.Drawing.Point(34, 7)
    $box.Size = New-Object System.Drawing.Size(960, 20)
    $box.BackColor = $C_PANEL
    $box.ForeColor = $C_INK
    $box.BorderStyle = "None"
    $slot1.Controls.Add($box)

    # ---- 表格卡片外框：列头和列表填满内部，只露出 1px 描边 ----
    $tableFrame = New-Object System.Windows.Forms.Panel
    $tableFrame.Location = New-Object System.Drawing.Point(17, 177)
    $tableFrame.Size = New-Object System.Drawing.Size(1006, 440)
    $tableFrame.Anchor = "Top,Bottom,Left,Right"
    $tableFrame.BackColor = $C_BG
    $tableFrame.add_Paint({
        param($s, $e)
        $fp = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(128, $C_LINE.R, $C_LINE.G, $C_LINE.B), 1)
        $e.Graphics.DrawRectangle($fp, 0, 0, $s.Width - 1, $s.Height - 1)
        $fp.Dispose()
    })
    $g.Controls.Add($tableFrame)

    # ---- 列头：自己画。ListView 原生表头改不了颜色，只能关掉 ----
    $colW = @(96, 78, 76, 480, 56, 78, 56, 60)
    $colT = @('状态', '补丁', '编号', '游戏', '引擎', '原文', '译文', '体积')
    $hdr = New-Object System.Windows.Forms.Panel
    $hdr.Location = New-Object System.Drawing.Point(18, 178)
    $hdr.Size = New-Object System.Drawing.Size(1004, 28)
    $hdr.Anchor = "Top,Left,Right"
    $hdr.BackColor = $C_PANEL
    $hdr.Tag = @{ W = $colW; T = $colT; F = (New-Object System.Drawing.Font($F_MAIN, 8.5)) }
    $hdr.add_Paint({
        param($s, $e)
        $gr = $e.Graphics
        $tg = $s.Tag
        $br = New-Object System.Drawing.SolidBrush ($C_GREY)
        $x = 8
        for ($i = 0; $i -lt $tg.W.Count; $i++) {
            $gr.DrawString($tg.T[$i], $tg.F, $br, $x, 7)
            $x += $tg.W[$i]
        }
        $br.Dispose()
        $pen = New-Object System.Drawing.Pen ($C_LINE), 1
        $gr.DrawLine($pen, 0, $s.Height - 1, $s.Width, $s.Height - 1)
        $pen.Dispose()
    })
    $g.Controls.Add($hdr)

    $lv = New-Object Scarlet.GameListView
    $lv.Location = New-Object System.Drawing.Point(18, 206)
    $lv.Size = New-Object System.Drawing.Size(1004, 410)
    $lv.Anchor = "Top,Bottom,Left,Right"
    $lv.View = "Details"
    $lv.HeaderStyle = "None"
    $lv.FullRowSelect = $true
    $lv.MultiSelect = $false
    $lv.HideSelection = $false
    $lv.ShowItemToolTips = $true
    $lv.BackColor = $C_LOG
    $lv.ForeColor = [System.Drawing.Color]::FromArgb(206, 202, 222)
    $lv.BorderStyle = "None"
    for ($i = 0; $i -lt $colT.Count; $i++) { [void]$lv.Columns.Add($colT[$i], $colW[$i]) }
    $rowLinePen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(22, $C_LINE.R, $C_LINE.G, $C_LINE.B), 1)
    # 事件回调脱离当前函数作用域后不能稳定读取局部变量；画笔直接挂在控件 Tag 上。
    $lv.Tag = @{ RowLinePen = $rowLinePen }
    # 行高用 1px 宽的图列表撑开，不然 102 行糊成一片
    $rowImg = New-Object System.Windows.Forms.ImageList
    $rowImg.ImageSize = New-Object System.Drawing.Size(1, 30)
    $rowImg.ColorDepth = "Depth32Bit"
    $lv.SmallImageList = $rowImg
    # 所有内容都在 DrawSubItem 绘制；不要在 DrawItem 铺不透明整行，否则悬停的 item-only 重绘会抹掉文字。
    $lv.OwnerDraw = $true
    $lv.NormalRowColor = $C_LOG
    $lv.AlternateRowColor = $C_BG
    $lv.SelectedRowColor = $C_PANEL_HI
    # 整行自绘已搬进 Scarlet.GameListView（C#）：每一格不再回调 PowerShell 脚本块，
    # 滚动一帧从约 42ms 降到几毫秒。画面与原 PowerShell 绘制逐项一致。
    $lv.GoldColor  = $C_GOLD
    $lv.NeonColor  = $C_NEON
    $lv.Neon2Color = $C_NEON2
    $lv.GreyColor  = $C_GREY
    $lv.InkColor   = $C_INK
    $lv.WhiteColor = $C_WHITE
    $lv.LineColor  = $C_LINE
    $lv.WarnColor  = [System.Drawing.Color]::FromArgb(214, 120, 128)
    $lv.SlotInk    = [System.Drawing.Color]::FromArgb(214, 206, 220)
    $lv.DimGold    = [System.Drawing.Color]::FromArgb(214, 178, 112)
    $lv.Covers     = $script:CoverCache
    # 悬停补绘、鼠标抬起和选中行切换由 Scarlet.GameListView 统一按整行排队刷新，
    # 不再在 PowerShell 里用定时器只刷状态列，避免蓝底残留、丢字和延迟恢复。
    $g.Controls.Add($lv)

    # ---- 主题滚动条：盖掉 ListView 自带的系统浅色滚动条 ----
    # 它是贴在原生滚动条正上方的同尺寸控件（位置宽度按列表实际留白算），
    # 列宽、行高、滚动范围、翻页行为全都不变，只是外观换成和界面一致的暗色皮肤。
    $sb = Add-ThemedScrollBar -ListView $lv -Container $g
    if ($null -ne $sb) { $sb.BackColor = $C_LOG }

    # 外框只做 1px 描边衬底；WinForms 先加入的控件位于 z-order 顶层，必须显式置底，否则会盖住列头和列表。
    $tableFrame.SendToBack()

    # 游戏名列随窗口宽度伸缩；其余列保持固定，避免宽屏下右侧留下大片空列。
    $syncGameColumns = {
        try {
            $clientW = [int]$lv.ClientSize.Width
            if ($clientW -le 0) { return }
            $fixedW = 0
            for ($ci = 0; $ci -lt $colW.Count; $ci++) { if ($ci -ne 3) { $fixedW += [int]$colW[$ci] } }
            $gameW = [Math]::Max(220, $clientW - $fixedW - 6)
            if ([int]$colW[3] -ne $gameW) {
                $colW[3] = $gameW
                $hdr.Tag.W = $colW
                if ($lv.Columns.Count -gt 3) { $lv.Columns[3].Width = $gameW }
                $hdr.Invalidate()
            }
        } catch { }
    }
    $g.add_Resize($syncGameColumns)

    $bottomLine = New-Object System.Windows.Forms.Panel
    $bottomLine.SetBounds(18, 622, 1004, 1)
    $bottomLine.Anchor = "Bottom,Left,Right"
    $bottomLine.BackColor = [System.Drawing.Color]::FromArgb(90, $C_LINE.R, $C_LINE.G, $C_LINE.B)
    $g.Controls.Add($bottomLine)

    $hint = New-Object System.Windows.Forms.Label
    $hint.Location = New-Object System.Drawing.Point(20, 632)
    $hint.Size = New-Object System.Drawing.Size(800, 18)
    $hint.Anchor = "Bottom,Left,Right"
    $hint.Text = "双击一行 = 启动游戏"
    $hint.Font = New-Object System.Drawing.Font($F_MAIN, 8.25)
    $hint.ForeColor = [System.Drawing.Color]::FromArgb(178, 170, 184)
    $g.Controls.Add($hint)

    $hint2 = New-Object System.Windows.Forms.Label
    $hint2.Location = New-Object System.Drawing.Point(20, 651)
    $hint2.Size = New-Object System.Drawing.Size(820, 18)
    $hint2.Anchor = "Bottom,Left,Right"
    $hint2.Text = ""
    $hint2.Font = New-Object System.Drawing.Font($F_MAIN, 8.25)
    $hint2.ForeColor = $C_GREY
    $g.Controls.Add($hint2)

    $btnGameBack = New-Object System.Windows.Forms.Button
    $btnGameBack.Text = '返回主菜单'
    $btnGameBack.Add_Click({ $g.Close() }.GetNewClosure())
    $g.Controls.Add($btnGameBack)
    Set-EmbeddedBackButton $g $btnGameBack

    # 封面懒加载：下载放到线程池（Scarlet.CoverStore），UI 线程只做「读磁盘已有文件」。
    # 原来在 UI 线程上跑 Invoke-WebRequest，一张 130~180ms，几十张连着来就是
    # 「打开后卡一两秒、滚动一顿一顿」；现在网络完全不在 UI 线程上。
    $coverTimer = New-Object System.Windows.Forms.Timer
    $coverTimer.Interval = 120
    $coverTimer.Tag = $g
    $coverTimer.add_Tick({
        param($ts, $te)
        $fm = [System.Windows.Forms.Form]$ts.Tag
        if ($null -eq $fm -or $fm.IsDisposed -or $null -eq $fm.Tag.List) { $ts.Stop(); return }
        $cvT0 = [DateTime]::UtcNow
        $done = $false
        $pending = $false
        $budget = $false
        $cvDir = Join-Path $script:RootDir '输出\封面缓存'
        foreach ($pit in $fm.Tag.List.Items) {
            $sid = [string]$pit.CoverSid
            $u = [string]$pit.CoverUrl
            if (-not $u -or -not $sid) { continue }
            if ($script:CoverCache.ContainsKey($sid) -or $script:CoverFail.ContainsKey($sid)) { continue }
            $p = Join-Path $cvDir ($sid + '.jpg')
            if ([System.IO.File]::Exists($p)) {
                # 磁盘已有：直接读进内存。一轮里尽量多读，但给 40ms 时间预算，
                # 超了就留给下一轮 —— 既把「17 张 = 17 次整表重绘」压成 1~2 次，
                # 又不会让单次 tick 读几十张把 UI 线程占住。
                $im = $null
                try {
                    $fs = [System.IO.File]::OpenRead($p)
                    $ms = New-Object System.IO.MemoryStream
                    $fs.CopyTo($ms)
                    $fs.Close()
                    $ms.Position = 0
                    $im = [System.Drawing.Image]::FromStream($ms)
                } catch { $im = $null }
                if ($null -ne $im) { $script:CoverCache[$sid] = $im; $done = $true }
                else { $script:CoverFail[$sid] = $true }
                if (([DateTime]::UtcNow - $cvT0).TotalMilliseconds -ge 40) { $budget = $true; break }
                continue
            }
            # 磁盘没有：交给后台线程下载，本轮不阻塞
            $st = [Scarlet.CoverStore]::StateOf($sid)
            if ($st -eq -1) {
                if (-not [System.IO.Directory]::Exists($cvDir)) { [void](New-Item -ItemType Directory -Path $cvDir -Force) }
                [void][Scarlet.CoverStore]::TryBegin($sid, $u, $p)
                $pending = $true
            }
            elseif ($st -eq 0) { $pending = $true }
            elseif ($st -eq 2) { $script:CoverFail[$sid] = $true }
        }
        if ($done) {
            $fm.Tag.List.Invalidate()
            if ($script:glTraceOn) {
                $cvMs = [int]([DateTime]::UtcNow - $cvT0).TotalMilliseconds
                if ($cvMs -ge 20) { Write-GameListTrace ("  cover-tick ${cvMs}ms") }
            }
        }
        # 还有磁盘待读（超预算）或后台下载在飞：继续下一轮
        if ($budget -or $pending) { return }
        $ts.Stop()
        Write-GameListTrace ('cover done dlcount=' + $script:dlCount + ' dlms=' + [int]$script:dlMs)
    })

    # 数据挂到窗体 Tag，列表由顶层函数 Update-GameList 重建（事件回调里不再依赖局部变量）
    $g.Tag = @{
        Rows = $rows; List = $lv; Hint = $hint; Hint2 = $hint2
        Chips = $chips; Filter = '全部'
        StateMap = $null; EngMap = $null; TransCount = $null; Prog = $lblProg
        Scanning = $false; ScanList = $null; ScanIdx = 0; ScanTotal = 0; Timer = $null
        Patching = $false; PatchList = $null; PatchIdx = 0; PatchTotal = 0; PatchTimer = $null
        CoverTimer = $coverTimer
        # 统一反馈层状态（按钮=状态位 / Prog=进度位 / Hint=结果播报位）
        BtnScan = $btnScan; BtnPatch = $btnPatch; BtnClean = $btnClean
        FbMode = ''; FbBusy = $false; FbHold = $false
        FbBtn = $null; FbBtnText = ''; FbCurItem = ''
    }
    $g.add_Shown({
        param($s, $e)
        $fm = $s.FindForm()
        try { & $syncGameColumns } catch { }
        if ($null -ne $fm -and $null -ne $fm.Tag -and $null -ne $fm.Tag.CoverTimer) { $fm.Tag.CoverTimer.Start() }
    })
    $g.add_FormClosed({
        param($s, $e)
        try {
            $gameLv = $s.Tag.List
            if ($null -ne $gameLv -and $null -ne $gameLv.Tag -and $null -ne $gameLv.Tag.RowLinePen) {
                $gameLv.Tag.RowLinePen.Dispose()
                $gameLv.Tag.RowLinePen = $null
            }
        } catch { }
    })
    # 提示行不再用全局变量保存：统一走反馈层（Tag.Hint），跨页也能安全调用
    Write-GameListTrace ('controls-ms=' + $glOpen.ElapsedMilliseconds)
    Update-GameList $g ""
    $box.add_TextChanged({
        param($s, $e)
        $fm2 = $s.FindForm()
        # 用户主动搜索 = 交还提示行（运行中不动，免得把进度提示冲掉）
        Release-FbHold $fm2
        Update-GameList $fm2 $s.Text
    })

    # ---- 一键体检：只跑 MV / MZ（其余抽不了文本），一次一条喂 Timer，窗口不至于假死 ----
    $btnScan.Add_Click({
        param($s, $e)
        $f = $s.FindForm()
        if ($null -eq $f) { return }
        $tag = $f.Tag
        # 已在跑就不再静默 return：明确回一句「点到了、正在跑、跑到哪了」
        if ($tag.Scanning) {
            Set-FbHint $f ("体检还在跑　·　已完成 $($tag.ScanIdx) / $($tag.ScanTotal)　·　请等它跑完") $true $C_GOLD
            return
        }
        if ($tag.Patching) {
            Set-FbHint $f ("查补丁还在跑　·　已完成 $($tag.PatchIdx) / $($tag.PatchTotal)　·　请等它跑完") $true $C_GOLD
            return
        }
        $cand = @()
        foreach ($r in $tag.Rows) {
            $eng = [string]$tag.EngMap[[string]$r.槽位]
            if ($eng -eq 'MV' -or $eng -eq 'MZ' -or $eng -eq 'RenPy') { $cand += [pscustomobject]@{ Slot = [string]$r.槽位; R = $r } }
        }
        if ($cand.Count -eq 0) {
            Show-AppMessage "没有能体检的条目（需要 MV / MZ / Ren'Py 结构）。" "体检完成" $f
            Set-FbHint $f '没有能体检的条目（需要 MV / MZ / Ren''Py 结构）' $true $C_GOLD
            return
        }
        $tag.ScanList = $cand
        $tag.ScanIdx = 0
        $tag.ScanTotal = $cand.Count
        $tag.Scanning = $true
        # 方案 A：按钮立刻进入运行态（提亮 + 换状态词）；方案 C：底部播报阶段
        Start-FbRun $f 'scan' '体检中' "体检中　·　共 $($cand.Count) 条　·　正在准备"
        Update-FbProg $f "体检 0 / $($cand.Count)"
        $tmr = New-Object System.Windows.Forms.Timer
        $tmr.Interval = 30
        $tmr.Tag = $f
        $tmr.add_Tick({
            param($ts, $te)
            $fm = [System.Windows.Forms.Form]$ts.Tag
            $tg = $fm.Tag
            if ($tg.ScanIdx -ge $tg.ScanTotal) {
                $ts.Stop()
                $tg.Scanning = $false
                $tg.StateMap = $null
                Save-StateCache
                Update-GameList $fm ''
                # 统计结论，和进度一起播报（这行以前刚显示就被自动刷新盖掉了）
                $und = 0; $zh = 0
                if ($null -ne $tg.StateMap) {
                    foreach ($k in $tg.StateMap.Keys) {
                        $bk = Get-StateBucket ([string]$tg.StateMap[$k])
                        if ($bk -eq '待翻译') { $und++ }
                        elseif ($bk -eq '已汉化') { $zh++ }
                    }
                }
                $msg = "体检完成：$($tg.ScanTotal) 条"
                if ($und -gt 0 -or $zh -gt 0) { $msg += "　·　待翻译 $und 条　·　已是中文 $zh 条" }
                Stop-FbRun $fm "体检完成：$($tg.ScanTotal) 条" $msg $true
                return
            }
            $one = $tg.ScanList[$tg.ScanIdx]
            $tg.ScanIdx = $tg.ScanIdx + 1
            Update-FbProg $fm "体检 $($tg.ScanIdx) / $($tg.ScanTotal)"
            # 播报失败绝不能连累体检本身，单独兜一层
            try {
                $nm = Get-FbName $fm $one.R $one.Slot
                if ($nm -ne $tg.FbCurItem) {
                    Update-FbItem $fm $nm "体检中　·　正在检查《$nm》"
                }
            } catch { }
            try {
                $r = $one.R
                $dir = [string]$r.目录
                $eng = Get-GameEngine $dir
                if ($eng -eq 'RenPy') {
                    # 不抽文本，只扫 game\tl：判定走语言包，几十毫秒一条
                    $st2 = Get-RenPyRowState $one.Slot $dir
                    $cc = Get-StateCache
                    if ($null -ne $tg.TransCount -and $cc.ContainsKey($one.Slot)) { $tg.TransCount[$dir] = [int]$cc[$one.Slot].Trans }
                } else {
                    $dd = Get-GameDataDir $dir $eng
                    if ($dd) {
                        $orig = Get-GameTexts $dd
                        $lg = Get-TextLanguage $orig
                        $tf = @(Find-TransFiles $dir)
                        $kind = [string]$lg.Kind
                        if ($kind -ne '日文原文' -and $kind -ne '已是中文' -and $kind -ne '无文本') { $kind = '无文本' }
                        Set-RowState $one.Slot $kind ([int]$orig.Count) ([int]$lg.JpR) ([int]$lg.ZhR) ($tf.Count)
                        if ($null -ne $tg.TransCount) { $tg.TransCount[$dir] = $tf.Count }
                    }
                }
            } catch { }
            [Scarlet.ScarletPump]::Drain()
        })
        $tag.Timer = $tmr
        $tmr.Start()
    })

    # ---- 查补丁：拿目录名问 2DFan 有没有现成汉化补丁，一条一条走 Timer，界面不假死 ----
    $btnPatch.Add_Click({
        param($s, $e)
        $f = $s.FindForm()
        if ($null -eq $f) { return }
        $tag = $f.Tag
        # 同上：已在跑就明确回话，不再静默吞掉
        if ($tag.Patching) {
            Set-FbHint $f ("查补丁还在跑　·　已完成 $($tag.PatchIdx) / $($tag.PatchTotal)　·　请等它跑完") $true $C_GOLD
            return
        }
        if ($tag.Scanning) {
            Set-FbHint $f ("体检还在跑　·　已完成 $($tag.ScanIdx) / $($tag.ScanTotal)　·　请等它跑完") $true $C_GOLD
            return
        }
        if ($null -eq $tag.StateMap) { Release-FbHold $f; Update-GameList $f '' }
        $c = Get-StateCache
        $cand = @()
        foreach ($r in $tag.Rows) {
            $slot = [string]$r.槽位
            if ((Get-StateBucket ([string]$tag.StateMap[$slot])) -eq '已汉化') { continue }
            if ($c.ContainsKey($slot) -and [string]$c[$slot].Patch -ne '') { continue }
            $nm = ''
            if ($null -ne $tag.TitleMap -and $tag.TitleMap.ContainsKey($slot)) { $nm = [string]$tag.TitleMap[$slot] }
            if (-not $nm) {
                $d = [string]$r.目录
                $sp = $d.LastIndexOfAny([char[]]@('\', '/'))
                if ($sp -ge 0 -and $sp -lt $d.Length - 1) { $nm = $d.Substring($sp + 1) } else { $nm = $d }
            }
            if (-not $nm) { continue }
            $cand += [pscustomobject]@{ Slot = $slot; Name = $nm; Dir = [string]$r.目录 }
        }
        if ($cand.Count -eq 0) {
            Show-AppMessage "能检查的条目都已检查；已是中文的游戏无需重复查询。" "补丁检查完成" $f
            Set-FbHint $f '能检查的条目都已检查；已是中文的游戏无需重复查询' $true $C_GOLD
            return
        }
        $tag.PatchList = $cand
        $tag.PatchIdx = 0
        $tag.PatchTotal = $cand.Count
        $tag.Patching = $true
        # 方案 A：按钮进入运行态；方案 C：底部播报阶段
        Start-FbRun $f 'patch' '查询中' "查补丁中　·　共 $($cand.Count) 条　·　正在准备"
        Update-FbProg $f "查补丁 0 / $($cand.Count)"
        $pt = New-Object System.Windows.Forms.Timer
        $pt.Interval = 40
        $pt.Tag = $f
        $pt.add_Tick({
            param($ts, $te)
            $fm = [System.Windows.Forms.Form]$ts.Tag
            $tg = $fm.Tag
            if ($tg.PatchIdx -ge $tg.PatchTotal) {
                $ts.Stop()
                $tg.Patching = $false
                $tg.StateMap = $null
                Update-GameList $fm ''
                $hit = 0
                if ($null -ne $tg.List) {
                    foreach ($pit in $tg.List.Items) {
                        if ($pit.SubItems.Count -ge 2 -and $null -ne $pit.SubItems[1].Tag -and [string]$pit.SubItems[1].Tag -eq '1') { $hit++ }
                    }
                }
                $msg = "查补丁完成：$($tg.PatchTotal) 条"
                if ($hit -gt 0) { $msg += "　·　有现成补丁 $hit 条" }
                Stop-FbRun $fm "查补丁完成：$($tg.PatchTotal) 条" $msg $true
                return
            }
            $one = $tg.PatchList[$tg.PatchIdx]
            $tg.PatchIdx = $tg.PatchIdx + 1
            Update-FbProg $fm "查补丁 $($tg.PatchIdx) / $($tg.PatchTotal)"
            # 播报失败绝不能连累查询本身，单独兜一层
            try {
                $nm = [string]$one.Name
                if ($nm -ne $tg.FbCurItem) {
                    Update-FbItem $fm $nm "查补丁中　·　正在查询《$nm》"
                }
            } catch { }
            try {
                $res = Probe-GamePatch $one.Name
                Set-RowPatch $one.Slot $res.hit $res.note $res.items
                $txt = switch ($res.hit) { '1' { '有' } '0' { '—' } '-1' { '?' } default { '' } }
                foreach ($pit in $tg.List.Items) {
                    if ([string]$pit.Name -eq $one.Dir) {
                        $pit.SubItems[1].Text = $txt
                        $pit.SubItems[1].Tag = $res.hit
                        $pit.ToolTipText = $pit.ToolTipText + "`n补丁：" + $res.note
                        break
                    }
                }
                $tg.List.Invalidate()
            } catch { }
            [Scarlet.ScarletPump]::Drain()
        })
        $tag.PatchTimer = $pt
        $pt.Start()
    })

    # ---- 清理失效：目录已经不在的条目，从清单里整条去掉（先备份）----
    $btnClean.Add_Click({
        param($s, $e)
        $f = $s.FindForm()
        if ($null -eq $f) { return }
        $tag = $f.Tag
        # 有别的任务在跑就拦下：两个任务共用同一个进度位，撞一起只会看不清
        if ($tag.Scanning) {
            Set-FbHint $f ("体检还在跑　·　已完成 $($tag.ScanIdx) / $($tag.ScanTotal)　·　请等它跑完") $true $C_GOLD
            return
        }
        if ($tag.Patching) {
            Set-FbHint $f ("查补丁还在跑　·　已完成 $($tag.PatchIdx) / $($tag.PatchTotal)　·　请等它跑完") $true $C_GOLD
            return
        }
        # 方案 A：点下去先点亮按钮，等于回一句「收到了」
        Start-FbRun $f 'clean' '清理中' '清理中　·　正在统计失效条目'
        $dead = 0
        foreach ($r in $tag.Rows) {
            # 目录字段为空/缺失时不能直接丢给 Test-Path（空串会抛参数错，整个清理崩掉），
            # 空目录一律按「有效」处理，宁可不清也不误删。
            $dir = ''
            try { $dir = [string]$r.目录 } catch { $dir = '' }
            if (-not $dir) { continue }
            if (-not (Test-Path -LiteralPath $dir)) { $dead++ }
        }
        if ($dead -eq 0) {
            Stop-FbRun $f '' '没有目录失效的条目，清单是干净的' $true
            Show-AppMessageBox("没有目录失效的条目，清单是干净的。", "提示") | Out-Null
            return
        }
        $msg = "有 $dead 条的目录已经不在（多半是挪了位置或删了）。`n`n清理会把这几条从清单里去掉，原清单先备份到输出目录。继续吗？"
        $ans = Show-AppMessageBox($msg, "清理失效条目", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
        if ($ans -ne 'Yes') {
            Stop-FbRun $f '' '已取消清理' $true
            return
        }
        try {
            $res = Write-PrunedManifest $tag.Rows
            $keep = @()
            foreach ($r in $tag.Rows) {
                $dir = ''
                try { $dir = [string]$r.目录 } catch { $dir = '' }
                if (-not $dir) { $keep += $r; continue }
                if (Test-Path -LiteralPath $dir) { $keep += $r }
            }
            $tag.Rows = $keep
            $tag.StateMap = $null
            $tag.EngMap = $null
            $tag.TransCount = $null
            Update-GameList $f ''
            # 方案 C：结果播报到底部提示行，带上备份路径
            Stop-FbRun $f '' "已清理 $($res.Dead) 条，剩 $($keep.Count) 条　·　原清单备份：$($res.Path)" $true
        } catch {
            Stop-FbRun $f '' ("清理失败：" + $_.Exception.Message) $false
            Show-AppMessageBox("清理失败：" + $_.Exception.Message, "错误") | Out-Null
        }
    })

    $lv.add_DoubleClick({
        param($s, $e)
        if ($s.SelectedItems.Count -eq 0) { return }
        # 用户主动操作：交还提示行
        Release-FbHold $s.FindForm()
        $it = $s.SelectedItems[0]
        $exe = [string]([pscustomobject]$it.Tag).主程序
        if (-not $exe -or -not (Test-Path -LiteralPath $exe)) {
            Show-AppMessageBox("找不到主程序：$exe", "提示") | Out-Null
            return
        }
        try {
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $exe
            $psi.WorkingDirectory = [System.IO.Path]::GetDirectoryName($exe)
            $psi.UseShellExecute = $false
            $psi.CreateNoWindow = $false
            [void][System.Diagnostics.Process]::Start($psi)
            Set-FbHint $script:gameForm ("  已启动：" + $it.SubItems[3].Text) $true $C_GREY
        } catch {
            Show-AppMessageBox("启动失败：$($_.Exception.Message)", "错误") | Out-Null
        }
    })

    # ---- 右键：条目动作（启动 / 开目录 / 抽原文 / 导入译文对账）----
    $script:ctxItem = $null
    $rowMenu = New-Object System.Windows.Forms.ContextMenuStrip
    $rowMenu.ShowImageMargin = $false
    $rowMenu.Font = New-Object System.Drawing.Font($F_MAIN, 9.5)
    $rowMenu.Renderer = New-Object Scarlet.DarkMenuRenderer
    $rowMenu.BackColor = $C_RAIL

    $mStart = New-Object System.Windows.Forms.ToolStripMenuItem
    $mStart.Text = "启动游戏"
    $mStart.Add_Click({
        $it = $script:ctxItem
        if ($null -eq $it) { return }
        $exe = [string]([pscustomobject]$it.Tag).主程序
        if (-not $exe -or -not (Test-Path -LiteralPath $exe)) {
            Show-AppMessageBox("找不到主程序：$exe", "提示") | Out-Null
            return
        }
        try {
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $exe
            $psi.WorkingDirectory = [System.IO.Path]::GetDirectoryName($exe)
            $psi.UseShellExecute = $false
            [void][System.Diagnostics.Process]::Start($psi)
            Set-FbHint $script:gameForm ("  已启动：" + $it.SubItems[3].Text) $true $C_GREY
        } catch {
            Show-AppMessageBox("启动失败：$($_.Exception.Message)", "错误") | Out-Null
        }
    })

    $mDir = New-Object System.Windows.Forms.ToolStripMenuItem
    $mDir.Text = "打开游戏目录"
    $mDir.Add_Click({
        $it = $script:ctxItem
        if ($null -eq $it) { return }
        $d = [string]$it.Name
        if (Test-Path -LiteralPath $d) { Start-Process explorer.exe -ArgumentList $d }
        else { Show-AppMessageBox("目录不存在：$d", "提示") | Out-Null }
    })

    $mOrig = New-Object System.Windows.Forms.ToolStripMenuItem
    $mOrig.Text = "只看原文（抽目录文本）"
    $mOrig.Add_Click({
        $it = $script:ctxItem
        if ($null -eq $it) { return }
        $dir = [string]$it.Name
        $eng = Get-GameEngine $dir
        if ($eng -eq 'RenPy') {
            $slot = [string]([pscustomobject]$it.Tag).槽位
            Set-FbHint $script:gameForm ("  正在读 Ren'Py 原文清单…") $true $C_GOLD
            [Scarlet.ScarletPump]::Drain()
            $orig = Get-RenPyOrig $slot
            if ($orig.Count -eq 0) {
                Show-AppMessageBox("RenPy原文.tsv 里没有这个槽位的记录，抽取可能还没跑过。", "提示") | Out-Null
                return
            }
            $empty = New-Object System.Collections.Specialized.OrderedDictionary
            Open-ComparePageSafe $it.SubItems[3].Text 'RenPy' $orig $empty '(原文源码，尚无译文)'
            Set-FbHint $script:gameForm (("  原文 {0} 条（去重）" -f $orig.Count)) $true $C_GREY
            return
        }
        $dd = Get-GameDataDir $dir $eng
        if (-not $dd) {
            Show-AppMessageBox("这个条目识别为「$eng」，目前只能处理 RPG Maker MV / MZ。", "提示") | Out-Null
            return
        }
        Set-FbHint $script:gameForm ("  正在抽取原文…") $true $C_GOLD
        [Scarlet.ScarletPump]::Drain()
        $orig = Get-GameTexts $dd
        Set-FbHint $script:gameForm (("  抽取完成：{0} 条原文（{1}）" -f $orig.Count, $eng)) $true $C_GREY
        Open-ComparePageSafe $it.SubItems[3].Text $eng $orig (New-Object System.Collections.Specialized.OrderedDictionary) '(未导入译文)'
    })

    $mImp = New-Object System.Windows.Forms.ToolStripMenuItem
    $mImp.Text = "导入译文并对照"
    $mImp.Add_Click({
        $it = $script:ctxItem
        if ($null -eq $it) { return }
        $dir = [string]$it.Name
        $eng = Get-GameEngine $dir
        if ($eng -eq 'RenPy') {
            $slot = [string]([pscustomobject]$it.Tag).槽位
            $ofd = New-Object System.Windows.Forms.OpenFileDialog
            $ofd.Title = "选择译文文件"
            $ofd.Filter = "译文 JSON (*.json)|*.json|所有文件 (*.*)|*.*"
            if ($ofd.ShowDialog() -ne 'OK') { return }
            $orig = Get-RenPyOrig $slot
            if ($orig.Count -eq 0) {
                Show-AppMessageBox("RenPy原文.tsv 里没有这个槽位的记录。", "提示") | Out-Null
                return
            }
            $trans = Read-TransJson $ofd.FileName
            Open-ComparePageSafe $it.SubItems[3].Text 'RenPy' $orig $trans $ofd.FileName
            Set-FbHint $script:gameForm (("  对账完成：原文 {0} · 译文 {1}" -f $orig.Count, $trans.Count)) $true $C_GREY
            return
        }
        $dd = Get-GameDataDir $dir $eng
        if (-not $dd) {
            Show-AppMessageBox("这个条目识别为「$eng」，目前只能处理 RPG Maker MV / MZ。", "提示") | Out-Null
            return
        }
        $ofd = New-Object System.Windows.Forms.OpenFileDialog
        $ofd.Title = "选择译文文件"
        $ofd.Filter = "译文 JSON (*.json)|*.json|所有文件 (*.*)|*.*"
        if ($ofd.ShowDialog() -ne 'OK') { return }
        Set-FbHint $script:gameForm ("  正在抽取原文并和译文对账…") $true $C_GOLD
        [Scarlet.ScarletPump]::Drain()
        $orig = Get-GameTexts $dd
        $trans = Read-TransJson $ofd.FileName
        Open-ComparePageSafe $it.SubItems[3].Text $eng $orig $trans $ofd.FileName
        Set-FbHint $script:gameForm (("  对账完成：原文 {0} · 译文 {1}" -f $orig.Count, $trans.Count)) $true $C_GREY
    })

    $mExp = New-Object System.Windows.Forms.ToolStripMenuItem
    $mExp.Text = "导出待译清单（JSON）"
    $mExp.Add_Click({
        $it = $script:ctxItem
        if ($null -eq $it) { return }
        $dir = [string]$it.Name
        $eng = Get-GameEngine $dir
        if ($eng -eq 'RenPy') {
            $slot = [string]([pscustomobject]$it.Tag).槽位
            $orig = Get-RenPyOrig $slot
            if ($orig.Count -eq 0) {
                Show-AppMessageBox("RenPy原文.tsv 里没有这个槽位的记录。", "提示") | Out-Null
                return
            }
            $sfd = New-Object System.Windows.Forms.SaveFileDialog
            $sfd.Title = "导出待译清单"
            $sfd.Filter = "JSON (*.json)|*.json"
            $sfd.FileName = ("{0}_待译.json" -f $it.SubItems[3].Text)
            if ($sfd.ShowDialog() -ne 'OK') { return }
            $h = New-Object System.Collections.Specialized.OrderedDictionary
            foreach ($k in $orig.Keys) { $h[$k] = '' }
            $json = $h | ConvertTo-Json -Depth 3
            [System.IO.File]::WriteAllText($sfd.FileName, $json, (New-Object System.Text.UTF8Encoding($true)))
            Set-FbHint $script:gameForm (("  已导出 {0} 条待译原文 → {1}" -f $orig.Count, $sfd.FileName)) $true $C_GREY
            return
        }
        $dd = Get-GameDataDir $dir $eng
        if (-not $dd) {
            Show-AppMessageBox("这个条目识别为「$eng」，目前只能处理 RPG Maker MV / MZ。", "提示") | Out-Null
            return
        }
        Set-FbHint $script:gameForm ("  正在抽取原文…") $true $C_GOLD
        [Scarlet.ScarletPump]::Drain()
        $orig = Get-GameTexts $dd
        if ($orig.Count -eq 0) {
            Show-AppMessageBox("没抽到文本，这个包可能不是标准 MV / MZ 结构（文本在插件或加密包里）。", "提示") | Out-Null
            return
        }
        $sfd = New-Object System.Windows.Forms.SaveFileDialog
        $sfd.Title = "导出待译清单"
        $sfd.Filter = "JSON (*.json)|*.json"
        $sfd.FileName = ("{0}_待译.json" -f $it.SubItems[3].Text)
        if ($sfd.ShowDialog() -ne 'OK') { return }
        $h = New-Object System.Collections.Specialized.OrderedDictionary
        foreach ($k in $orig.Keys) { $h[$k] = '' }
        $json = $h | ConvertTo-Json -Depth 3
        [System.IO.File]::WriteAllText($sfd.FileName, $json, (New-Object System.Text.UTF8Encoding($true)))
        Set-FbHint $script:gameForm (("  已导出 {0} 条待译原文 → {1}" -f $orig.Count, $sfd.FileName)) $true $C_GREY
    })

    $mAuto = New-Object System.Windows.Forms.ToolStripMenuItem
    $mAuto.Text = "用目录里的译文文件直接对照"
    $mAuto.Add_Click({
        param($s, $e)
        $it = $script:ctxItem
        if ($null -eq $it) { return }
        $dir = [string]$it.Name
        $eng = Get-GameEngine $dir
        if ($eng -eq 'RenPy') {
            $slot = [string]([pscustomobject]$it.Tag).槽位
            $info = Get-RenPyTl $dir
            if (-not $info.Has) {
                Show-AppMessageBox("这个条目没有自带中文语言包（game\tl 下没有 chinese），只能先「导出待译清单」。", "提示") | Out-Null
                return
            }
            Set-FbHint $script:gameForm ("  正在读自带中文包…") $true $C_GOLD
            [Scarlet.ScarletPump]::Drain()
            $orig = Get-RenPyOrig $slot
            if ($orig.Count -eq 0) {
                Show-AppMessageBox("RenPy原文.tsv 里没有这个槽位的记录。", "提示") | Out-Null
                return
            }
            $trans = Get-RenPyTlTrans $dir
            if ($trans.Count -eq 0) {
                Show-AppMessageBox("语言包 tl\" + $info.Lang + " 里没解析出「原文→译文」配对，多半是只留了 .rpyc（发布版），文本不可直接读。", "提示") | Out-Null
                return
            }
            Set-FbHint $script:gameForm (("  自带译文对账：原文 {0} · 译文 {1}" -f $orig.Count, $trans.Count)) $true $C_GREY
            Open-ComparePageSafe $it.SubItems[3].Text 'RenPy' $orig $trans ("自带 tl\" + $info.Lang)
            return
        }
        $dd = Get-GameDataDir $dir $eng
        if (-not $dd) {
            Show-AppMessageBox("这个条目识别为「$eng」，暂时只能处理 RPG Maker MV / MZ。", "提示") | Out-Null
            return
        }
        $tf = Find-TransFiles $dir
        if ($tf.Count -eq 0) {
            Show-AppMessageBox("这个目录里没扫到现成的译文文件。可以先「导出待译清单」，或者手动「导入译文并对照」。", "提示") | Out-Null
            return
        }
        # 多个就往一份里挑：优先带 translated 字样的、再按体积大的
        $pick = $tf[0]
        foreach ($x in $tf) { if ($x -match 'translated') { $pick = $x } }
        Set-FbHint $script:gameForm ("  正在抽取原文并对账…") $true $C_GOLD
        [Scarlet.ScarletPump]::Drain()
        $orig = Get-GameTexts $dd
        $trans = Read-TransJson $pick
        if ($trans.Count -eq 0) {
            Show-AppMessageBox("这个文件读不出键值对（不是 {原文:译文} 结构）：`n$pick", "提示") | Out-Null
            return
        }
        Set-FbHint $script:gameForm (("  现成译文对账完成：原文 {0} · 译文 {1}" -f $orig.Count, $trans.Count)) $true $C_GREY
        Open-ComparePageSafe $it.SubItems[3].Text $eng $orig $trans $pick
    })

    $mLang = New-Object System.Windows.Forms.ToolStripMenuItem
    $mLang.Text = "检测这个包的语言（抽样）"
    $mLang.Add_Click({
        param($s, $e)
        $it = $script:ctxItem
        if ($null -eq $it) { return }
        $dir = [string]$it.Name
        $eng = Get-GameEngine $dir
        if ($eng -eq 'RenPy') {
            $info = Get-RenPyTl $dir
            $slot = [string]([pscustomobject]$it.Tag).槽位
            $nOrig = 0
            $st = Get-RenPyStatCache
            if ($st.ContainsKey($slot)) { $nOrig = [int]$st[$slot] }
            $msg = "条目：" + $it.SubItems[3].Text + "`n引擎：Ren'Py" + "`n`n"
            if ($nOrig -gt 0) { $msg += "抽取到的原文：" + $nOrig + " 条`n" }
            if ($info.Has) {
                $msg += "自带语言包 game\tl\" + $info.Lang + "`n文件 " + $info.Files + " 个 · " + [math]::Round($info.Bytes / 1MB, 2) + " MB · " + $info.Blocks + " 个 translate 块`n"
                $msg += "判定：已汉化（启动默认走这个语言包，不用再翻）"
            } else {
                $msg += "game\tl 下没有中文语言包`n判定：待翻译（需要自己起一个 tl\chinese）"
            }
            Show-AppMessageBox($msg, "检测结果") | Out-Null
            Set-FbHint $script:gameForm ("  检测完成：Ren'Py · " + $it.SubItems[3].Text) $true $C_GREY
            return
        }
        $dd = Get-GameDataDir $dir $eng
        if (-not $dd) {
            Show-AppMessageBox("这个条目识别为「$eng」，暂时只能抽 RPG Maker MV / MZ。", "提示") | Out-Null
            return
        }
        Set-FbHint $script:gameForm ("  正在抽样抽取文本…") $true $C_GOLD
        [Scarlet.ScarletPump]::Drain()
        $orig = Get-GameTexts $dd
        $lg = Get-TextLanguage $orig
        $tf = Find-TransFiles $dir
        $msg = "条目：" + $it.SubItems[3].Text + "`n引擎：" + $eng + "`n`n原文共 " + $orig.Count + " 条（抽样 " + $lg.N + " 条判定）`n"
        if ($lg.N -gt 0) {
            $msg += "带日文假名：" + $lg.JpR + "%　纯汉字：" + $lg.ZhR + "%`n判定：" + $lg.Kind
            if ($lg.Kind -eq '已是中文') { $msg += "（多半是现成的汉化版，没必要再翻）" }
            if ($lg.Kind -eq '日文原文') { $msg += "（原文是日文，需要翻译）" }
        } else {
            $msg += "没抽到文本（可能不是标准 MV / MZ 结构）"
        }
        if ($tf.Count -gt 0) { $msg += "`n`n目录里现成的译文文件：" + ($tf -join "`n") }
        else { $msg += "`n`n目录里没有现成的译文文件。" }
        Show-AppMessageBox($msg, "检测结果") | Out-Null
        Set-FbHint $script:gameForm ("  检测完成：" + $lg.Kind + "　" + $it.SubItems[3].Text) $true $C_GREY
    })

    $mProbe = New-Object System.Windows.Forms.ToolStripMenuItem
    $mProbe.Text = "查这一条有没有汉化补丁（只看 2DFan）"
    $mProbe.Add_Click({
        $it = $script:ctxItem
        if ($null -eq $it) { return }
        $slot = [string]([pscustomobject]$it.Tag).槽位
        $nm = [string]$it.SubItems[3].Text
        if (-not $nm) { return }
        $fm = $it.ListView.FindForm()
        if ($null -ne $fm -and $null -ne $fm.Tag.Hint) { $fm.Tag.Hint.Text = "  正在查补丁：" + $nm + " …" }
        [Scarlet.ScarletPump]::Drain()
        $res = Probe-GamePatch $nm
        Set-RowPatch $slot $res.hit $res.note $res.items
        $txt = switch ($res.hit) { '1' { '有' } '0' { '—' } '-1' { '?' } default { '' } }
        $it.SubItems[1].Text = $txt
        $it.SubItems[1].Tag = $res.hit
        $it.ToolTipText = $it.ToolTipText + "`n补丁：" + $res.note
        if ($null -ne $it.ListView) { $it.ListView.Invalidate() }
        if ($null -ne $fm -and $null -ne $fm.Tag.Hint) {
            $fm.Tag.Hint.Text = "  补丁查询：" + $res.note + "　·　" + $nm + "（右键「找现成汉化补丁」看具体条目）"
        }
    })

    $mPatch = New-Object System.Windows.Forms.ToolStripMenuItem
    $mPatch.Text = "找现成汉化补丁（多站检索）"
    $mPatch.Add_Click({
        $it = $script:ctxItem
        if ($null -eq $it) { return }
        $gname = $it.SubItems[3].Text
        $gdir = [string]$it.Name
        Show-PatchSearch $gname $gdir
    })

    # “找别的游戏”是浏览发现，跟补丁不是一类事，单独一项，结果也不进补丁表
    $mSim = New-Object System.Windows.Forms.ToolStripMenuItem
    $mSim.Text = "找同厂 / 同题材的其它游戏…"
    $mSim.Add_Click({
        $it = $script:ctxItem
        if ($null -eq $it) { return }
        $gname = $it.SubItems[3].Text
        if (-not $gname) { return }
        $ownerW = [System.Windows.Forms.Form]::ActiveForm
        Show-SimilarGames $gname $ownerW
    })

    # 欧美 SLG 在 2DFan 上查不到是必然的（那站只收日系 gal），得去 F95 看
    $mF95 = New-Object System.Windows.Forms.ToolStripMenuItem
    $mF95.Text = "去 F95zone 搜这个（欧美 SLG 用）"
    $mF95.Add_Click({
        $it = $script:ctxItem
        if ($null -eq $it) { return }
        $nm = [string]$it.SubItems[3].Text
        if (-not $nm) { return }
        $q = [uri]::EscapeDataString($nm)
        try { Start-Process "https://f95zone.to/search/?q=$q" } catch { }
    })

    [void]$rowMenu.Items.Add($mStart)
    [void]$rowMenu.Items.Add($mDir)
    [void]$rowMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    [void]$rowMenu.Items.Add($mOrig)
    [void]$rowMenu.Items.Add($mExp)
    [void]$rowMenu.Items.Add($mImp)
    [void]$rowMenu.Items.Add($mAuto)
    [void]$rowMenu.Items.Add($mLang)
    [void]$rowMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    [void]$rowMenu.Items.Add($mProbe)
    [void]$rowMenu.Items.Add($mPatch)
    [void]$rowMenu.Items.Add($mF95)
    [void]$rowMenu.Items.Add($mSim)

    $mAuth = New-Object System.Windows.Forms.ToolStripMenuItem
    $mAuth.Text = "登录态（一处登录，长期复用）"
    $miCheck = New-Object System.Windows.Forms.ToolStripMenuItem
    $miCheck.Text = "检查当前登录态"
    $miCheck.Add_Click({ Show-PatchLoginState })
    $miOpen = New-Object System.Windows.Forms.ToolStripMenuItem
    $miOpen.Text = "打开专用登录窗口"
    $miOpen.Add_Click({ Start-PatchLoginWindow })
    $miSync = New-Object System.Windows.Forms.ToolStripMenuItem
    $miSync.Text = "登录后：导出 cookie 到脚本"
    $miSync.Add_Click({ Update-PatchCookies })
    [void]$mAuth.DropDownItems.Add($miCheck)
    [void]$mAuth.DropDownItems.Add($miOpen)
    [void]$mAuth.DropDownItems.Add($miSync)
    [void]$rowMenu.Items.Add($mAuth)

    $mProxy = New-Object System.Windows.Forms.ToolStripMenuItem
    $mProxy.Text = "加速器"
    $miPPick = New-Object System.Windows.Forms.ToolStripMenuItem
    $miPPick.Text = "选择 / 更换加速器程序…"
    $miPPick.Add_Click({ Edit-PatchProxy })
    $miPState = New-Object System.Windows.Forms.ToolStripMenuItem
    $miPState.Text = "查看状态"
    $miPState.Add_Click({ Show-PatchProxy })
    $miPToggle = New-Object System.Windows.Forms.ToolStripMenuItem
    $miPToggle.Text = "自动启停：开 / 关"
    $miPToggle.Add_Click({ Toggle-PatchProxy })
    [void]$mProxy.DropDownItems.Add($miPPick)
    [void]$mProxy.DropDownItems.Add($miPState)
    [void]$mProxy.DropDownItems.Add($miPToggle)
    [void]$rowMenu.Items.Add($mProxy)
    # 菜单项内边距：文字别贴着边，高度松一点（渲染器只管颜色，间距得自己给）
    foreach ($mi in $rowMenu.Items) {
        if ($mi -is [System.Windows.Forms.ToolStripMenuItem]) { $mi.Padding = New-Object System.Windows.Forms.Padding(14, 5, 14, 5) }
        elseif ($mi -is [System.Windows.Forms.ToolStripSeparator]) { $mi.AutoSize = $false; $mi.Height = 7 }
    }
    $rowMenu.Padding = New-Object System.Windows.Forms.Padding(0, 4, 0, 4)

    $lv.ContextMenuStrip = $rowMenu
    # 右键时定位到光标下的行（标准做法：Opening 里判断，避免自己 Show 与系统菜单打架）
    $rowMenu.add_Opening({
        param($s, $e)
        $ctrl = $s.SourceControl
        if ($null -eq $ctrl) { return }
        # 用户主动右键 = 交还提示行，后面这些动作会自己往底部写状态
        Release-FbHold $ctrl.FindForm()
        $pt = $ctrl.PointToClient([System.Windows.Forms.Cursor]::Position)
        $hit = $ctrl.GetItemAt($pt.X, $pt.Y)
        if ($null -eq $hit) {
            if ($ctrl.SelectedItems.Count -gt 0) { $hit = $ctrl.SelectedItems[0] }
        }
        if ($null -eq $hit) { $e.Cancel = $true; return }
        $ctrl.SelectedItems.Clear()
        $hit.Selected = $true
        $script:ctxItem = $hit
    })

    $script:gameForm = $g
    $g.add_FormClosed({ $script:gameForm = $null; Stop-UiHeartbeat 'formclosed' })
    Show-AppPage $g
    Write-GameListTrace ('OPEN shown-ms=' + $glOpen.ElapsedMilliseconds)
    # 首次绘制完成后再打一个点：这时用户才真正看到列表
    $g.add_Paint({
        param($ps, $pe)
        if ($script:glFirstPaint) { return }
        $script:glFirstPaint = $true
        Write-GameListTrace ('OPEN firstpaint-ms=' + $glOpen.ElapsedMilliseconds)
    })
})

# WinForms 事件 + GetNewClosure 的模块作用域可能按名字找不到脚本函数，
# 直接捕获函数体；点击时用 & 调用，避免四个任务卡报“无法识别 Start-Task”。
$startTaskHandler = ${function:Start-Task}
foreach ($t in $script:tasks) {
    $btn = $script:btnMap[$t.Id]
    $taskCopy = $t
    $taskRunner = $startTaskHandler
    $btn.add_Click({ param($s, $e) & $taskRunner $taskCopy }.GetNewClosure())
}

$btnStop.add_Click({
    if ($script:proc -and -not $script:proc.HasExited) {
        cmd /c ("taskkill /PID $($script:proc.Id) /T /F") | Out-Null
        Append-Log "已请求停止（含子进程）"
        $btnStop.Enabled = $false
    }
})

# “加速器”小键：点一下弹菜单（状态 / 自动启停开关）
$proxyMenu = New-Object System.Windows.Forms.ContextMenuStrip
$proxyMenu.ShowImageMargin = $false
$proxyMenu.Font = New-Object System.Drawing.Font($F_MAIN, 9.5)
$proxyMenu.BackColor = $C_RAIL
try { $proxyMenu.Renderer = New-Object Scarlet.DarkMenuRenderer } catch { }
$pmPick = New-Object System.Windows.Forms.ToolStripMenuItem
$pmPick.Text = "选择 / 更换加速器程序…"
$pmPick.Add_Click({ Edit-PatchProxy })
$pmState = New-Object System.Windows.Forms.ToolStripMenuItem
$pmState.Text = "查看加速器状态"
$pmState.Add_Click({ Show-PatchProxy })
$pmToggle = New-Object System.Windows.Forms.ToolStripMenuItem
$pmToggle.Text = "自动启停：开 / 关"
$pmToggle.Add_Click({ Toggle-PatchProxy })
[void]$proxyMenu.Items.Add($pmPick)
[void]$proxyMenu.Items.Add($pmState)
[void]$proxyMenu.Items.Add($pmToggle)
$proxyMenu.Padding = New-Object System.Windows.Forms.Padding(0, 4, 0, 4)
foreach ($mi in $proxyMenu.Items) {
    if ($mi -is [System.Windows.Forms.ToolStripMenuItem]) {
        $mi.Padding = New-Object System.Windows.Forms.Padding(14, 5, 14, 5)
    }
}
$btnProxy.add_Click({
    $proxyMenu.Show([System.Windows.Forms.Cursor]::Position)
})

# “找游戏”：库里没有的游戏也能直接按名字去 2DFan 找同厂 / 同题材
$btnFind.add_Click({
    Show-SimilarGames '' $form
})

$btnSites.add_Click({
    if ($null -ne $script:siteEmbedForm -and -not $script:siteEmbedForm.IsDisposed) {
        try {
            $script:siteEmbedForm.BringToFront()
            return
        } catch { $script:siteEmbedForm = $null }
    }
    Show-Sites $form '' $main
})

$form.add_FormClosing({
    Save-Config
    if ($script:proc -and -not $script:proc.HasExited) {
        cmd /c ("taskkill /PID $($script:proc.Id) /T /F") 2>&1 | Out-Null
    }
})

$form.add_Load({

    # 免得窗口可见之后再整窗重排一次 —— 那正是「黑块中间态」的来源。
    if (-not $script:uiLaidOut) { Layout-All; $script:uiLaidOut = $true }
    try { [Scarlet.Native]::DarkTitle($form.Handle) } catch { }
    # 立绘动画不在这里启动：它每帧都要高质量缩放整张 856x810 的立绘，
    # 跟首帧绘制抢同一个 UI 线程，会把「一次画完」拖成「一块一块补」——
    # 那正是启动时看到半成品界面的原因。改由「落位之后」再启动。
    if ($Shot -and $ShotRunning) { Set-Running $true "运行中 12s" }
    # 日志首行已在 Initialize-StartupUi 里（露脸之前）写好；
    # 坐标、缩放、模块 ID 等开发信息写入诊断文件。
    try {
        $iconInfo = if ($form.Icon) { "已加载 $($form.Icon.Width)px" } else { '未加载' }
        $taskIds = ($script:tasks | ForEach-Object { $_.Id }) -join ', '
        Write-DiagFile ("启动摘要: root={0}; icon={1}; tasks={2} [{3}]; art=v{4}; versionButton=x{5},y{6},w{7},h{8}; SC={9}; client={10}x{11}" -f `
            $txtRoot.Text, $iconInfo, $script:tasks.Count, $taskIds, $ArtVer, `
            $btnVer.Left, $btnVer.Top, $btnVer.Width, $btnVer.Height, $script:SC, `
            $form.ClientSize.Width, $form.ClientSize.Height)
    } catch { }
    if ($Shot -and $script:shotTimer) { $script:shotTimer.Start() }
})

# ---------------- 缩放节流 ----------------
# 拖边缘时 Resize 每移动一像素就来一次，而 Layout-All 要跑几十个 SetBounds（走 PS 绑定很慢），
# 每次都跑就会明显卡顿+闪。改成 80ms 最多重排一次，松手由 Chrome 的回调立即补一次最终布局。
$script:layoutPending = $false
$script:layoutTimer = New-Object System.Windows.Forms.Timer
$script:layoutTimer.Interval = 60
$script:layoutTimer.add_Tick({
    $script:layoutTimer.Stop()
    if ($script:layoutPending) { $script:layoutPending = $false; Layout-All }
})
$form.add_Resize({

    $script:layoutPending = $true
    if (-not $script:layoutTimer.Enabled) { $script:layoutTimer.Start() }
})

# ---------------- 无头体检：供自动化测试直接跑缓存层，不抢鼠标、不开游戏页 ----------------
if ($ScanOnce) {
    $scanStartedAt = Get-Date
    $manifestFile = Join-Path $OutDir '主程序清单_最新.json'
    if (-not (Test-Path -LiteralPath $manifestFile)) {
        throw "找不到主程序清单：$manifestFile"
    }

    $scanStamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $scanArchive = Join-Path $OutDir ("体检命令行_{0}" -f $scanStamp)
    New-Item -ItemType Directory -Path $scanArchive -Force | Out-Null

    $stateFile = Join-Path $OutDir '游戏状态.json'
    $backupFile = ''
    if (Test-Path -LiteralPath $stateFile) {
        $backupFile = Join-Path $scanArchive '游戏状态_体检前.json'
        Copy-Item -LiteralPath $stateFile -Destination $backupFile -Force
    }

    $scanRows = Get-Content -LiteralPath $manifestFile -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($null -eq $scanRows) { $scanRows = @() }
    elseif ($scanRows -isnot [System.Array]) { $scanRows = @($scanRows) }

    $scanCandidates = New-Object System.Collections.Generic.List[object]
    foreach ($r in $scanRows) {
        $dir = [string]$r.目录
        $eng = Get-GameEngine $dir
        if ($eng -eq 'MV' -or $eng -eq 'MZ' -or $eng -eq 'RenPy') {
            $scanCandidates.Add([pscustomobject]@{ Slot = [string]$r.槽位; Dir = $dir; Engine = $eng; R = $r }) | Out-Null
        }
    }

    $scanErrors = New-Object System.Collections.Generic.List[object]
    $scanTotal = $scanCandidates.Count
    for ($scanIdx = 0; $scanIdx -lt $scanTotal; $scanIdx++) {
        $one = $scanCandidates[$scanIdx]
        [Console]::WriteLine(("体检中 {0}/{1} {2} [{3}]" -f ($scanIdx + 1), $scanTotal, $one.Slot, $one.Engine))
        try {
            $r = $one.R
            $dir = [string]$r.目录
            $eng = Get-GameEngine $dir
            if ($eng -eq 'RenPy') {
                [void](Get-RenPyRowState $one.Slot $dir)
            } else {
                $dd = Get-GameDataDir $dir $eng
                if ($dd) {
                    $orig = Get-GameTexts $dd
                    $lg = Get-TextLanguage $orig
                    $tf = @(Find-TransFiles $dir)
                    $kind = [string]$lg.Kind
                    if ($kind -ne '日文原文' -and $kind -ne '已是中文' -and $kind -ne '无文本') { $kind = '无文本' }
                    Set-RowState $one.Slot $kind ([int]$orig.Count) ([int]$lg.JpR) ([int]$lg.ZhR) ($tf.Count) 'headless-scan'
                }
            }
        } catch {
            [Console]::WriteLine(("  失败 {0}: {1}" -f $one.Slot, $_.Exception.Message))
            $scanErrors.Add([pscustomobject]@{ Slot = $one.Slot; Message = $_.Exception.Message }) | Out-Null
        }
    }

    Save-StateCache
    $stateCache = Get-StateCache
    $langCounts = [ordered]@{}
    foreach ($entry in $stateCache.Values) {
        $lang = [string]$entry.Lang
        if (-not $lang) { $lang = '(空)' }
        if ($langCounts.Contains($lang)) { $langCounts[$lang] = [int]$langCounts[$lang] + 1 }
        else { $langCounts[$lang] = 1 }
    }

    # PS5.1 的 [ordered] 哈希表直接接收泛型 List 会抛 ArgumentException，先物化成 object[]。
    $scanErrorItems = @($scanErrors.ToArray())
    $scanRowCount = @($scanRows).Count
    $scanStateCount = [int]$stateCache.Count
    $scanErrorCount = [int]$scanErrors.Count
    $scanResult = [ordered]@{
        Time = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
        ElapsedSeconds = [math]::Round(((Get-Date) - $scanStartedAt).TotalSeconds, 1)
        Mode = 'HeadlessScanOnce'
        TotalRows = $scanRowCount
        CandidateCount = $scanTotal
        StateCount = $scanStateCount
        LangCounts = $langCounts
        ErrorCount = $scanErrorCount
        Errors = $scanErrorItems
        BackupFile = $backupFile
        ArchiveDir = $scanArchive
        StateFile = $stateFile
    }

    if (-not $ScanResultPath) {
        $ScanResultPath = Join-Path $scanArchive '体检结果.json'
    }
    $scanResult | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $ScanResultPath -Encoding UTF8
    [Console]::WriteLine("体检完成：$scanTotal 条；结果：$ScanResultPath")
    $form.Dispose()
    return
}

# ---------------- 启动 ----------------
if ($SelfTest) {
    "任务模块：{0} 个" -f $script:tasks.Count
    foreach ($t in $script:tasks) { "  {0}  {1}  确认={2}  内联={3}  Runner={4}  追问={5}" -f $t.Id, $t.Name, $t.NeedsConfirm, $t.Inline, $t.Script, $(if ($t.FollowUp) { $t.FollowUp.Script } else { '无' }) }
    "控件数：任务砖 {0} / 工具栏 {1}" -f $grid.Controls.Count, $tools.Controls.Count
    "立绘：{0}" -f $(if ($chibi.Art) { "$($chibi.Art.Width)x$($chibi.Art.Height)" } else { '未加载' })
    $form.Dispose()
    return
}

# 自截图模式：起窗后把界面画进 PNG，然后自己关掉（用于验收，不打扰使用）
if ($Shot) {
    $script:shotTimer = New-Object System.Windows.Forms.Timer
    $script:shotTimer.Interval = 1500
    $script:shotTimer.add_Tick({
        $script:shotTimer.Stop()
        try {
            $bmp = New-Object System.Drawing.Bitmap $form.Width, $form.Height
            $form.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle 0, 0, $form.Width, $form.Height))
            $png = Join-Path $OutDir $(if ($ShotRunning) { "界面预览_运行中.png" } else { "界面预览.png" })
            $bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
            $bmp.Dispose()
        } catch {
        }
        $form.Close()
    })
}

# 验收：只打开「同厂 / 同题材」窗，画图后自关（-ShotSimilar empty 渲染“空搜索框”初始态）
if ($ShotSimilar) {
    $shotTo = Join-Path $OutDir '相似游戏预览.png'
    $seed = if ($ShotSimilar -eq 'empty') { '' } else { $ShotSimilar }
    Show-SimilarGames $seed $null $shotTo
    $form.Dispose()
    return
}

if ($ShotFindUi) {
    # 验收：找游戏页真机实拍（含类型下拉展开态）——自绘控件和弹出面板只有屏幕抓才准
    # 第 7 个参数是「屏幕抓图路径」，弹层是独立顶层窗，DrawToBitmap 抓不到
    # 这里走真实路径：主窗可见 → 这一页内嵌到工作区（非模态）。
    # 模态对话框里 owned 弹层会被立刻 deactivate 掉，抓不到展开态，所以不能走 ShowDialog。
    $shotTo = Join-Path $OutDir '找游戏实拍.png'
    if (Test-Path -LiteralPath $shotTo) { Remove-Item -LiteralPath $shotTo -Force }
    $form.Show()
    [Scarlet.ScarletPump]::Drain()
    Show-SimilarGames '' $form '' '' 'score' $false $shotTo
    # 非模态，Show-SimilarGames 立刻返回，截图定时器还在跑；这里等它出图
    # 这里用 Application.DoEvents() 是**有意为之**：验收路径要驱动 WinForms Timer
    # （WM_TIMER），而 [Scarlet.ScarletPump]::Drain() 只排空已排队消息、不生成定时器消息，
    # 换成 Drain() 会导致截图定时器永远不触发。界面运行时路径仍一律禁用 DoEvents。
    $deadline = (Get-Date).AddSeconds(25)
    while (-not (Test-Path -LiteralPath $shotTo) -and (Get-Date) -lt $deadline) {
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 120
    }
    $form.Dispose()
    return
}

if ($ShotFindNarrow) {
    # 验收：找游戏页窄窗（最小宽度 700）布局——搜索条上 5 个控件 + 输入框在窄屏下不打架
    $shotTo = Join-Path $OutDir '找游戏窄窗预览.png'
    if (Test-Path -LiteralPath $shotTo) { Remove-Item -LiteralPath $shotTo -Force }
    # 主窗不显示 → 这一页走 ShowDialog 模态独立窗，截图定时器能跑完整流程
    Show-SimilarGames '' $null $shotTo '' 'score' $false '' 700
    $form.Dispose()
    return
}

if ($ShotFind) {
    # 验收：复刻主窗体「找游戏」按钮路径——主窗体先 Show，找游戏窗以它为 owner 模态弹出并自动搜
    $shotTo = Join-Path $OutDir '找游戏_find预览.png'
    $form.Show()
    [Scarlet.ScarletPump]::Drain()
    Show-SimilarGames $ShotFind $form $shotTo
    # 主窗可见 → 这一页内嵌（非模态），Show-SimilarGames 会立刻返回；
    # 截图定时器还在跑，这里等它出图，否则 Dispose 掉主窗会把定时器一起带走
    # 同上：验收路径需要驱动 WinForms Timer（WM_TIMER），只能靠 DoEvents；
    # 界面运行时路径仍一律禁用 DoEvents。
    $deadline = (Get-Date).AddSeconds(25)
    while (-not (Test-Path -LiteralPath $shotTo) -and (Get-Date) -lt $deadline) {
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 120
    }
    $form.Dispose()
    return
}

if ($ShotSub) {
    $shotTo = Join-Path $OutDir '作品下载预览.png'
    Show-SubjectDownloads $ShotSub '' $null $shotTo
    $form.Dispose()
    return
}

# 验收：补丁搜索页的真实数据渲染（-ShotPatch "游戏名" [-ShotPatchDir <目录>]）
if ($ShotPatch) {
    $shotTo = Join-Path $OutDir '补丁搜索预览.png'
    $dir = $ShotPatchDir
    if (-not $dir) {
        # 没给目录就从主程序清单里按游戏名找一个
        $mf0 = Join-Path $OutDir '主程序清单_最新.json'
        if (Test-Path -LiteralPath $mf0) {
            try {
                $rows0 = Get-Content -LiteralPath $mf0 -Raw -Encoding UTF8 | ConvertFrom-Json
                if ($null -ne $rows0 -and $rows0 -isnot [System.Array]) { $rows0 = @($rows0) }
                foreach ($r in $rows0) {
                    if ([string]$r.目录 -like "*$ShotPatch*") { $dir = [string]$r.目录; break }
                }
            } catch { }
        }
    }
    Show-PatchSearch $ShotPatch $dir $shotTo
    # 再抓一张真机屏幕：系统 ListView 的原生滚动条属于非客户区，DrawToBitmap 抓不准
    $shotReal = Join-Path $OutDir '补丁搜索实拍.png'
    Show-PatchSearch $ShotPatch $dir '' $shotReal
    $form.Dispose()
    return
}

# 验收：译文对照页的真实数据渲染（-ShotCompare <游戏目录>）
if ($ShotCompare) {
    $shotTo = Join-Path $OutDir '译文对照预览.png'
    $dir = $ShotCompare
    $eng = Get-GameEngine $dir
    Write-ConsoleLine ("[验收] 目录=" + $dir + " 引擎=" + $eng)
    $orig = @{}
    if ($eng -eq 'RenPy') {
        $orig = Get-RenPyOrig ''
        Write-ConsoleLine ("[验收] RenPy 原文 " + $orig.Count + " 条")
    } else {
        $dd = Get-GameDataDir $dir $eng
        Write-ConsoleLine ("[验收] 数据目录=" + $dd)
        if ($dd) { $orig = Get-GameTexts $dd }
        Write-ConsoleLine ("[验收] 原文 " + $orig.Count + " 条")
    }
    $empty = New-Object System.Collections.Specialized.OrderedDictionary
    $nm = Split-Path -Leaf $dir
    Show-Compare $nm $eng $orig $empty '(未导入译文)' $shotTo
    $form.Dispose()
    return
}

# 验收：按类型浏览的渲染（-ShotTag RPG / -ShotTag "青梅竹马|三角关系" / 加 -ShotOrder new -ShotHuman）
if ($ShotTag) {
    $shotTo = Join-Path $OutDir '类型浏览预览.png'
    Show-SimilarGames '' $null $shotTo $ShotTag $ShotOrder ([bool]$ShotHuman)
    $form.Dispose()
    return
}

# 验收：网站清单窗的渲染（-ShotSites）
if ($ShotSites) {
    $shotTo = Join-Path $OutDir '网站清单预览.png'
    Show-Sites $null $shotTo
    $form.Dispose()
    return
}

# 验收：游戏列表窗的渲染（-ShotGames）。列表是独立窗口（Show 非模态），要等它填完再截
if ($ShotGames) {
    $shotTo = Join-Path $OutDir '游戏列表预览.png'
    $form.Show()
    # 屏幕实拍抓的是整块虚拟屏，桌面上只要有别的窗口在前就拍不到本程序，
    # 所以验收期间把主窗置顶；拍完再撤掉。
    try { $form.TopMost = $true } catch { }
    [Scarlet.ScarletPump]::Drain()
    # BevelButton 是自绘控件，没有 PerformClick，只能反射调 protected 的 OnClick
    $miClick = [System.Windows.Forms.Control].GetMethod('OnClick', [System.Reflection.BindingFlags]'Instance,NonPublic')
    [void]$miClick.Invoke($btnGames, @([System.EventArgs]::Empty))
    $deadline = (Get-Date).AddSeconds(60)
    while ((Get-Date) -lt $deadline) {
        [Scarlet.ScarletPump]::Drain()
        Start-Sleep -Milliseconds 150
        $gf0 = $script:gameForm
        if ($null -eq $gf0 -or $gf0.IsDisposed) { continue }
        if ($null -eq $gf0.Tag -or $null -eq $gf0.Tag.List) { continue }
        if ($gf0.Tag.List.Items.Count -gt 0) { break }
    }
    Start-Sleep -Milliseconds 500
    [Scarlet.ScarletPump]::Drain()
    $gf = $script:gameForm
    if ($null -ne $gf -and -not $gf.IsDisposed) {
        try {
            $bmp = New-Object System.Drawing.Bitmap $gf.Width, $gf.Height
            $gf.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle 0, 0, $gf.Width, $gf.Height))
            $bmp.Save($shotTo)
            $bmp.Dispose()
            # DrawToBitmap 抓不到列表这类原生控件，屏幕实拍才是真实观感
            try {
                # 屏幕实拍抓的是整块虚拟屏：前台若有别的窗口挡着就拍不到列表，
                # 所以先把游戏清单窗提到最前再截图。
                try {
                    $gf.TopMost = $true
                    $gf.BringToFront()
                    $gf.Activate()
                } catch { }
                [Scarlet.ScarletPump]::Drain()
                Start-Sleep -Milliseconds 400
                $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen
                $scr = New-Object System.Drawing.Bitmap $vs.Width, $vs.Height
                $gg = [System.Drawing.Graphics]::FromImage($scr)
                $gg.CopyFromScreen($vs.Left, $vs.Top, 0, 0, (New-Object System.Drawing.Size($vs.Width, $vs.Height)))
                $gg.Dispose()
                $scr.Save((Join-Path $OutDir '游戏列表实拍.png'))
                $scr.Dispose()
                try { $gf.TopMost = $false } catch { }
            } catch { }
        } catch { }
        $gf.Close()
    } else {
    }
    try { $form.TopMost = $false } catch { }
    $form.Dispose()
    return
}

# ---------------- 启动收尾：初始化全部完成，窗口才露脸 ----------------
# 目标：程序一可见就是「已初始化完成」的完整界面，
#       不再出现黑块 / 空卡 / 半成品的启动过渡画面。
#
# WinForms 的坑（这次要解决的就是它）：
#   每个控件都是独立 HWND、各自一块后备存储。窗口一露脸，
#   没画过的子控件区域会先露出新建 HWND 的初始白块（纯白 255,255,255），
#   再由消息队列里的 WM_PAINT 一块一块补齐 —— 实测要 900ms 才画完，
#   用户看到的那段「启动 / 加载 / 过渡画面」就是这么来的。
#   （屏幕实拍口径验证：首个可见帧 97% 白，最后一帧 0.04% 白。）
#
# 现在的做法：
#   1) 句柄先建出来（窗口仍不可见）：DarkTitle、Chrome 都要句柄
#   2) 排版 + 数据刷新（Chrome / Layout-All / Update-LibCard / 日志首行）全部在不可见时完成
#   3) 窗口先「藏」起来：DWMWA_CLOAK 让它对用户完全不可见，
#      但 HWND 还在、照样收 WM_PAINT、照样把每一块画进自己的后备存储。
#      父窗口第一次 Paint 完背景的那一刻，在同一个消息回合里把整棵控件树同步画完，
#      画完才解除 cloak —— 用户看到的第一帧就是完整界面，中间没有任何中间态。
#   4) 立绘待机动画延后到露脸之后再启动：它每帧都要高质量缩放整张 856x810 的立绘，
#      跟首帧绘制抢同一个 UI 线程，会把首帧拖成「一块一块补」。
#
# 两条走不通的路（都实测过，别再走）：
#   · 离屏暂存（挪到 -32000,-32000 画完再挪回来）：
#     完全在屏幕外的窗口，Windows 根本不投递 WM_PAINT —— 实测挪回屏幕时
#     子控件还是一片空白，照样要 900ms 渐进补齐。
#   · RedrawWindow(RDW_ALLCHILDREN | RDW_UPDATENOW)：
#     画不到子控件 —— 子控件没有 update region，RedrawWindow 不会给它们发 WM_PAINT。
#     必须改成「InvalidateRect 造出 update region + UpdateWindow 立刻发 WM_PAINT」。
#   · DoEvents 绝不能用在首帧路径上：DoEvents 每处理完一条消息就允许 DWM 合成一次，
#     于是界面会一块一块地长出来。首帧必须在一个消息回合内画完整棵树。

# 1) 句柄先建出来（窗口此时仍不可见）
try { $null = $form.Handle } catch { }

# 2) 排版 + 数据刷新（建壳 / Layout-All / Update-LibCard / 日志首行）
Initialize-StartupUi

# 3) 立绘待机动画延后到露脸之后（见 Complete-StartupReveal）
$script:animDelay = New-Object System.Windows.Forms.Timer
$script:animDelay.Interval = 400
$script:animDelay.add_Tick({
    try { $script:animDelay.Stop() } catch { }
    try { $anim.Start() } catch { }
})

# 4) 露脸：整棵控件树在同一个消息回合里画完，然后窗口才对用户可见。
$script:startupRevealed = $false
$script:startupClock = [System.Diagnostics.Stopwatch]::StartNew()
function Write-StartupTrace([string]$msg) {
    try {
        if ($env:SCARLET_STARTUP_LOG) {
            $p = Join-Path $OutDir '_启动时序.log'
            Add-Content -LiteralPath $p -Value ((Get-Date -Format 'HH:mm:ss.fff') + ' ' + $msg)
        }
    } catch { }
}

function Complete-StartupReveal {
    if ($script:startupRevealed) { return }
    $script:startupRevealed = $true
    # 露脸前把「尺寸对齐 + 挂起重排」一次做完。
    # 无框窗口（FormBorderStyle=None）被 Chrome 手动加回了 WS_THICKFRAME，
    # 客户区比窗口小一圈（实测窗口 1550x1030、客户区 1534x1014）。
    # WinForms 的 ClientSize 缓存只在收到真实 WM_SIZE 时更新（实测合成的 WM_SIZE
    # 不生效，缓存仍是 1550x1030），而这条消息要等窗口真正显示之后才来 ——
    # 不同步的话：露脸前 Layout-All 按旧尺寸排版，露脸后 Resize 事件 + 60ms 节流器
    # 又整窗重排一次，用户看到的就是「界面刚出来又缩一截、整屏重画一遍」。
    # 所以只能在露脸这一刻（窗口已显示、缓存已修正、但还 cloak 着）补齐，
    # 补完再整棵树同步绘制，然后才解除 cloak。
    $real = 'n/a'
    try { $real = [Scarlet.Native]::SyncClientSize($form.Handle) } catch { }
    try { $script:layoutPending = $false; $script:layoutTimer.Stop() } catch { }
    try { Layout-All } catch { }
    Write-StartupTrace ('sync-client real=' + $real + ' winforms=' + $form.ClientSize.Width + 'x' + $form.ClientSize.Height)
    # 逐个子控件同步绘制：InvalidateRect 造 update region + UpdateWindow 立刻发 WM_PAINT
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $n = 0
    try { $n = [Scarlet.Native]::SyncPaintTree($form.Handle) } catch { }
    Write-StartupTrace ('sync-paint n=' + $n + ' ms=' + $sw.ElapsedMilliseconds)
    # 解除 cloak：这一刻用户第一次看到窗口，画面已经是完整的
    try { [void][Scarlet.Native]::Cloak($form.Handle, $false) } catch { }
    Write-StartupTrace ('reveal at ' + $script:startupClock.ElapsedMilliseconds + 'ms')
    try { $script:animDelay.Start() } catch { }
}

# 「藏」窗口。DWMWA_CLOAK = 13（用 17 会被 DWM 判成 E_INVALIDARG）。
# 返回码不为 0 说明系统/驱动不支持，退回旧路线即可，不影响功能。
$script:cloaked = $false
try { $script:cloaked = ([Scarlet.Native]::Cloak($form.Handle, $true) -eq 0) } catch { $script:cloaked = $false }
Write-StartupTrace ('cloak=' + $script:cloaked)

if ($script:cloaked) {
    # 父窗口第一次绘制完背景时就把整棵树同步画完并露脸。
    # （Shown 太晚：它排在几十条 WM_PAINT 之后，实测要等 1 秒多才轮到。）
    $form.add_Paint({
        if (-not $script:startupRevealed) { Complete-StartupReveal }
    })
    # 兜底一：万一 Paint 事件没来，Shown 时也露脸，绝不让窗口一直藏着。
    $form.add_Shown({
        if (-not $script:startupRevealed) { Complete-StartupReveal }
    })
    # 兜底二：8 秒后无论如何都露脸，绝不出现「程序启动了但看不见」。
    $script:revealGuard = New-Object System.Windows.Forms.Timer
    $script:revealGuard.Interval = 8000
    $script:revealGuard.add_Tick({
        try { $script:revealGuard.Stop() } catch { }
        if (-not $script:startupRevealed) { Complete-StartupReveal }
    })
    try { $script:revealGuard.Start() } catch { }
}
else {
    # 退路：露脸后在同一个消息回合里重画整棵树（效果不如 cloak，但不会出现白屏以外的异常）
    $form.add_Shown({
        try { [Scarlet.Native]::RedrawTree($form.Handle) | Out-Null } catch { }
        try { $script:animDelay.Start() } catch { }
    })
}

# 5) 此刻才显示（位置仍由 StartPosition=CenterScreen 决定，不做任何挪动）
[void]$form.ShowDialog()
