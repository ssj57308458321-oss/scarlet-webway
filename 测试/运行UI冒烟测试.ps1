# 真红网道 UI 冒烟测试（黑盒，兼容 Windows PowerShell 5.1）
# 只做：启动 -> 打开游戏清单 -> 选中第一行 -> 截图/取色 -> 校验返回键 -> 返回。
# 默认不启动扫描、补丁、解压等会改数据的任务；-RunScan 会先跑无头体检（只更新语言状态缓存）。
#
# 用法：
#   powershell -ExecutionPolicy Bypass -File .\测试\运行UI冒烟测试.ps1
#   powershell -ExecutionPolicy Bypass -File .\测试\运行UI冒烟测试.ps1 -CloseExisting
param(
    [string]$AppExe = '',
    [switch]$CloseExisting,
    [switch]$KeepOpen,
    [switch]$Full,
    [switch]$RunScan
)

$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$appDir = Split-Path -Parent $scriptDir
if ([string]::IsNullOrWhiteSpace($AppExe)) {
    $AppExe = Join-Path $appDir '真红网道.exe'
}
$outRoot = Join-Path $appDir '输出'
New-Item -ItemType Directory -Path $outRoot -Force | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$archiveDir = Join-Path $outRoot ("UI冒烟_" + $stamp)
New-Item -ItemType Directory -Path $archiveDir -Force | Out-Null

Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class ScarletUiSmokeWin32 {
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr hWnd, int X, int Y, int W, int H, bool Repaint);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr hWnd, out RECT lpRect);
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr hWnd, ref POINT lpPoint);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int X, int Y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint dwFlags, uint dx, uint dy, uint dwData, UIntPtr dwExtraInfo);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr hWndParent, EnumWindowsProc lpEnumFunc, IntPtr lParam);
    [DllImport("user32.dll")] public static extern int GetClassName(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);
    [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr hWnd, StringBuilder lpString, int nMaxCount);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hWnd, IntPtr hdcBlt, uint nFlags);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll", EntryPoint = "SendMessageW", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessageText(IntPtr hWnd, uint Msg, IntPtr wParam, string lParam);
    [DllImport("user32.dll")] public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);

    public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
    public struct POINT { public int X; public int Y; }

    public class TopWindowInfo {
        public IntPtr Handle;
        public uint ProcessId;
        public string ClassName;
        public string Title;
        public RECT Rect;
    }

    public static IntPtr FindListView(IntPtr root) {
        IntPtr found = IntPtr.Zero;
        EnumChildWindows(root, delegate(IntPtr h, IntPtr lp) {
            StringBuilder sb = new StringBuilder(128);
            GetClassName(h, sb, 128);
            if (sb.ToString().Contains("SysListView32")) { found = h; return false; }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    public static IntPtr FindButtonByText(IntPtr root, string text) {
        IntPtr found = IntPtr.Zero;
        EnumChildWindows(root, delegate(IntPtr h, IntPtr lp) {
            StringBuilder cls = new StringBuilder(128);
            StringBuilder txt = new StringBuilder(256);
            GetClassName(h, cls, 128);
            GetWindowText(h, txt, 256);
            if (cls.ToString().Contains("BUTTON") && txt.ToString() == text) { found = h; return false; }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    public static IntPtr FindEdit(IntPtr root) {
        IntPtr found = IntPtr.Zero;
        EnumChildWindows(root, delegate(IntPtr h, IntPtr lp) {
            StringBuilder sb = new StringBuilder(128);
            GetClassName(h, sb, 128);
            if (sb.ToString().IndexOf("EDIT", StringComparison.OrdinalIgnoreCase) >= 0) { found = h; return false; }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    public static IntPtr FindChildAtScreenPoint(IntPtr root, int screenX, int screenY) {
        IntPtr found = IntPtr.Zero;
        int bestArea = int.MaxValue;
        EnumChildWindows(root, delegate(IntPtr h, IntPtr lp) {
            if (!IsWindowVisible(h)) { return true; }
            RECT r;
            GetWindowRect(h, out r);
            if (screenX >= r.Left && screenX <= r.Right && screenY >= r.Top && screenY <= r.Bottom) {
                int area = (r.Right - r.Left) * (r.Bottom - r.Top);
                if (area < bestArea) { bestArea = area; found = h; }
            }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    public static void ClickWindow(IntPtr h) {
        RECT cr;
        GetClientRect(h, out cr);
        int x = (cr.Right - cr.Left) / 2;
        int y = (cr.Bottom - cr.Top) / 2;
        IntPtr lp = (IntPtr)((y << 16) | (x & 0xFFFF));
        PostMessage(h, 0x0201, (IntPtr)1, lp);
        System.Threading.Thread.Sleep(90);
        PostMessage(h, 0x0202, IntPtr.Zero, lp);
    }

    public static IntPtr FindSearchEditNearList(IntPtr root, IntPtr listView) {
        RECT lr;
        GetWindowRect(listView, out lr);
        IntPtr found = IntPtr.Zero;
        int bestBottom = int.MinValue;
        EnumChildWindows(root, delegate(IntPtr h, IntPtr lp) {
            StringBuilder sb = new StringBuilder(128);
            GetClassName(h, sb, 128);
            if (!sb.ToString().Contains("EDIT") || !IsWindowVisible(h)) { return true; }
            RECT er;
            GetWindowRect(h, out er);
            bool horizontalOverlap = er.Left < lr.Right && er.Right > lr.Left;
            bool aboveList = er.Bottom <= lr.Top + 8 && er.Bottom >= lr.Top - 90;
            if (horizontalOverlap && aboveList && er.Bottom > bestBottom) {
                bestBottom = er.Bottom;
                found = h;
            }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    public static IntPtr FindLabelByPrefix(IntPtr root, string prefix) {
        IntPtr found = IntPtr.Zero;
        EnumChildWindows(root, delegate(IntPtr h, IntPtr lp) {
            StringBuilder cls = new StringBuilder(128);
            StringBuilder txt = new StringBuilder(256);
            GetClassName(h, cls, 128);
            GetWindowText(h, txt, 256);
            string t = txt.ToString().Trim();
            if (cls.ToString().Contains("STATIC") && t.StartsWith(prefix, StringComparison.Ordinal)) { found = h; return false; }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    public static IntPtr FindStaticContains(IntPtr root, string text) {
        IntPtr found = IntPtr.Zero;
        EnumChildWindows(root, delegate(IntPtr h, IntPtr lp) {
            StringBuilder cls = new StringBuilder(128);
            StringBuilder txt = new StringBuilder(512);
            GetClassName(h, cls, 128);
            GetWindowText(h, txt, 512);
            if (cls.ToString().Contains("STATIC") && txt.ToString().Contains(text)) { found = h; return false; }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    public static List<TopWindowInfo> EnumTopWindows() {
        List<TopWindowInfo> list = new List<TopWindowInfo>();
        EnumWindows(delegate(IntPtr h, IntPtr lp) {
            if (!IsWindowVisible(h)) { return true; }
            uint wp;
            GetWindowThreadProcessId(h, out wp);
            StringBuilder cls = new StringBuilder(128);
            StringBuilder txt = new StringBuilder(256);
            GetClassName(h, cls, 128);
            GetWindowText(h, txt, 256);
            RECT r;
            GetWindowRect(h, out r);
            list.Add(new TopWindowInfo {
                Handle = h,
                ProcessId = wp,
                ClassName = cls.ToString(),
                Title = txt.ToString(),
                Rect = r
            });
            return true;
        }, IntPtr.Zero);
        return list;
    }

    public static List<TopWindowInfo> EnumTopWindows(uint pid) {
        List<TopWindowInfo> all = EnumTopWindows();
        List<TopWindowInfo> mine = new List<TopWindowInfo>();
        foreach (TopWindowInfo w in all) { if (w.ProcessId == pid) { mine.Add(w); } }
        return mine;
    }

    public static RECT RectOf(IntPtr h) {
        RECT r;
        GetWindowRect(h, out r);
        return r;
    }

    public static void SetText(IntPtr h, string text) {
        SendMessageText(h, 0x000C, IntPtr.Zero, text);
    }

    public static void PhysicalClick(int x, int y) {
        SetCursorPos(x, y);
        System.Threading.Thread.Sleep(120);
        mouse_event(0x0002, 0, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(90);
        mouse_event(0x0004, 0, 0, 0, UIntPtr.Zero);
    }

    public static void ClickListViewClient(IntPtr lv, int x, int y) {
        IntPtr lp = (IntPtr)((y << 16) | (x & 0xFFFF));
        PostMessage(lv, 0x0201, (IntPtr)1, lp);
        System.Threading.Thread.Sleep(80);
        PostMessage(lv, 0x0202, IntPtr.Zero, lp);
    }

    public static void PhysicalRightClick(int x, int y) {
        SetCursorPos(x, y);
        System.Threading.Thread.Sleep(120);
        mouse_event(0x0008, 0, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(90);
        mouse_event(0x0010, 0, 0, 0, UIntPtr.Zero);
    }

    public static void SendEscape() {
        keybd_event(0x1B, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(60);
        keybd_event(0x1B, 0, 2, UIntPtr.Zero);
    }

    public static void MouseWheel(int delta) {
        mouse_event(0x0800, 0, 0, (uint)delta, UIntPtr.Zero);
    }

    public static void EnsureVisible(IntPtr lv, int index) {
        SendMessage(lv, 0x1013, (IntPtr)index, IntPtr.Zero);
    }

    public static int ItemCount(IntPtr lv) {
        return (int)SendMessage(lv, 0x1004, IntPtr.Zero, IntPtr.Zero);
    }

    public static void ClickButtonMessage(IntPtr btn) {
        SendMessage(btn, 0x00F5, IntPtr.Zero, IntPtr.Zero);
    }
}
'@

function Save-WindowBitmap {
    param([IntPtr]$Handle, [string]$Path, [switch]$ClientOnly)
    $r = New-Object ScarletUiSmokeWin32+RECT
    if ($ClientOnly) {
        [void][ScarletUiSmokeWin32]::GetClientRect($Handle, [ref]$r)
    } else {
        [void][ScarletUiSmokeWin32]::GetWindowRect($Handle, [ref]$r)
        $r.Right = $r.Right - $r.Left
        $r.Bottom = $r.Bottom - $r.Top
        $r.Left = 0; $r.Top = 0
    }
    $w = [Math]::Max(1, $r.Right)
    $h = [Math]::Max(1, $r.Bottom)
    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $hdc = $g.GetHdc()
    try {
        [void][ScarletUiSmokeWin32]::PrintWindow($Handle, $hdc, 3)
    } finally {
        $g.ReleaseHdc($hdc)
        $g.Dispose()
    }
    $bmp.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
}

function Save-ScreenRect {
    param([int]$X, [int]$Y, [int]$Width, [int]$Height, [string]$Path)
    $w = [Math]::Max(1, $Width)
    $h = [Math]::Max(1, $Height)
    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $g.CopyFromScreen($X, $Y, 0, 0, (New-Object System.Drawing.Size($w, $h)))
        $bmp.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $g.Dispose()
        $bmp.Dispose()
    }
}

function Wait-ListViewCount {
    param([IntPtr]$ListView, [int]$Expected, [int]$TimeoutMs = 5000)
    $deadline = (Get-Date).AddMilliseconds($TimeoutMs)
    $last = -1
    while ((Get-Date) -lt $deadline) {
        $last = [ScarletUiSmokeWin32]::ItemCount($ListView)
        if ($last -eq $Expected) { return $true }
        Start-Sleep -Milliseconds 120
    }
    return ($last -eq $Expected)
}

function Get-WindowText {
    param([IntPtr]$Handle)
    $sb = New-Object System.Text.StringBuilder 512
    [void][ScarletUiSmokeWin32]::GetWindowText($Handle, $sb, 512)
    return $sb.ToString()
}

function Get-WindowClassName {
    param([IntPtr]$Handle)
    $sb = New-Object System.Text.StringBuilder 128
    [void][ScarletUiSmokeWin32]::GetClassName($Handle, $sb, 128)
    return $sb.ToString()
}

function Click-WindowAtRatio {
    param([IntPtr]$Window, [double]$XRatio, [double]$YRatio)
    $r = [ScarletUiSmokeWin32]::RectOf($Window)
    $x = $r.Left + [int](($r.Right - $r.Left) * $XRatio)
    $y = $r.Top + [int](($r.Bottom - $r.Top) * $YRatio)
    $child = [ScarletUiSmokeWin32]::FindChildAtScreenPoint($Window, $x, $y)
    if ($child -eq [IntPtr]::Zero) {
        throw "比例坐标 ($XRatio,$YRatio) 未找到子窗口，屏幕点 $x,$y"
    }
    [ScarletUiSmokeWin32]::ClickWindow($child)
    return $child
}

function Get-ListViewClientPoint {
    param([IntPtr]$ListView, [int]$X, [int]$Y)
    $p = New-Object ScarletUiSmokeWin32+POINT
    $p.X = $X; $p.Y = $Y
    [void][ScarletUiSmokeWin32]::ClientToScreen($ListView, [ref]$p)
    return $p
}

function Get-MainScreenShot {
    param([IntPtr]$MainWindow, [string]$Path)
    $r = [ScarletUiSmokeWin32]::RectOf($MainWindow)
    Save-ScreenRect $r.Left $r.Top ($r.Right - $r.Left) ($r.Bottom - $r.Top) $Path
}

function Get-RowColorStats {
    param([System.Drawing.Bitmap]$Bmp, [System.Drawing.Color]$Expected)
    $x0 = 4
    $x1 = [Math]::Min($Bmp.Width - 4, 980)
    $y0 = 5
    $y1 = [Math]::Min($Bmp.Height - 5, 27)
    $total = 0; $expectedCount = 0; $blueCount = 0
    for ($y = $y0; $y -le $y1; $y += 2) {
        for ($x = $x0; $x -le $x1; $x += 2) {
            $c = $Bmp.GetPixel($x, $y)
            $total++
            $distance = [Math]::Abs([int]$c.R - [int]$Expected.R) +
                        [Math]::Abs([int]$c.G - [int]$Expected.G) +
                        [Math]::Abs([int]$c.B - [int]$Expected.B)
            if ($distance -le 55) { $expectedCount++ }
            if ($c.B -gt 175 -and $c.R -lt 90 -and $c.G -gt 80 -and $c.G -lt 175) { $blueCount++ }
        }
    }
    $expectedRatio = if ($total -gt 0) { [Math]::Round($expectedCount / $total, 4) } else { 0 }
    $blueRatio = if ($total -gt 0) { [Math]::Round($blueCount / $total, 4) } else { 0 }
    [pscustomobject]@{
        Total = $total
        Expected = $expectedCount
        Blue = $blueCount
        ExpectedRatio = $expectedRatio
        BlueRatio = $blueRatio
    }
}

$checks = [ordered]@{}
$errors = @()
$process = $null
$mainHwnd = [IntPtr]::Zero
$lvHwnd = [IntPtr]::Zero
$colorStats = $null
$mainShot = Join-Path $archiveDir '游戏清单.png'
$rowShot = Join-Path $archiveDir '选中行.png'
$hoverShot = Join-Path $archiveDir '悬停.png'
$filterShot = Join-Path $archiveDir '筛选.png'
$searchShot = Join-Path $archiveDir '搜索.png'
$menuShot = Join-Path $archiveDir '右键菜单.png'
$tipShot = Join-Path $archiveDir '悬停提示.png'
$scrollShot = Join-Path $archiveDir '滚动后.png'
$scanShot = Join-Path $archiveDir '体检完成.png'
$stateFile = Join-Path $appDir '输出\游戏状态.json'
$scanInfo = [ordered]@{
    Requested = [bool]$RunScan
    Completed = $false
    Progress = ''
    CandidateCount = 0
    StateFile = $stateFile
    StateCount = 0
    LangCounts = @{}
    BackupFile = ''
    ResultFile = ''
    ElapsedSeconds = 0
}
$extendedInfo = [ordered]@{
    Filters = @()
    SearchKeyword = 'A5726'
    SearchCount = -1
    TooltipText = ''
    TooltipClass = ''
    ContextMenuClass = ''
    DiagnosticWindows = @()
    ScrollCount = -1
}

if ($RunScan) {
    $mainScript = Join-Path $appDir '图形界面.ps1'
    $scanResultPath = Join-Path $archiveDir '体检结果.json'
    $scanLogPath = Join-Path $archiveDir '体检运行日志.txt'
    if (-not (Test-Path -LiteralPath $mainScript)) { throw "找不到主脚本：$mainScript" }

    $ps51 = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $ps51)) { $ps51 = 'powershell.exe' }
    $scanOutput = & $ps51 -NoProfile -ExecutionPolicy Bypass -File $mainScript -ScanOnce -ScanResultPath $scanResultPath 2>&1
    $scanExit = $LASTEXITCODE
    $scanOutput | Set-Content -LiteralPath $scanLogPath -Encoding UTF8

    if ($scanExit -ne 0 -or -not (Test-Path -LiteralPath $scanResultPath)) {
        throw "无头体检失败，退出码 $scanExit；详见 $scanLogPath"
    }

    $scanResultObj = Get-Content -LiteralPath $scanResultPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $scanInfo.Completed = ($scanExit -eq 0 -and [int]$scanResultObj.ErrorCount -eq 0)
    $scanInfo.Progress = "体检完成：$($scanResultObj.CandidateCount) 条"
    $scanInfo.CandidateCount = [int]$scanResultObj.CandidateCount
    $scanInfo.StateCount = [int]$scanResultObj.StateCount
    $scanInfo.LangCounts = $scanResultObj.LangCounts
    $scanInfo.BackupFile = [string]$scanResultObj.BackupFile
    $scanInfo.ResultFile = $scanResultPath
    $scanInfo.ElapsedSeconds = $scanResultObj.ElapsedSeconds
    $checks.ScanCompleted = [bool]$scanInfo.Completed

    if (-not $scanInfo.Completed) {
        throw "体检完成但报告了 $($scanResultObj.ErrorCount) 个错误，详见 $scanResultPath"
    }
}

try {
    [void][ScarletUiSmokeWin32]::SetProcessDPIAware()

    if (-not (Test-Path -LiteralPath $AppExe)) { throw "找不到程序：$AppExe" }

    $existing = Get-Process -Name '真红网道' -ErrorAction SilentlyContinue
    if ($existing -and -not $CloseExisting) {
        throw '已有真红网道实例运行。请先关闭，或加 -CloseExisting 让测试自动关闭旧实例。'
    }
    if ($existing -and $CloseExisting) {
        foreach ($p in $existing) {
            try {
                [void]$p.CloseMainWindow()
                if (-not $p.WaitForExit(4000)) { Stop-Process -Id $p.Id -Force }
            } catch {
                Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
            }
        }
        Start-Sleep -Seconds 2
    }

    $process = Start-Process -FilePath $AppExe -WorkingDirectory $appDir -PassThru
    $deadline = (Get-Date).AddSeconds(35)
    while ((Get-Date) -lt $deadline) {
        $process.Refresh()
        if ($process.MainWindowHandle -ne [IntPtr]::Zero -and $process.Responding) {
            $mainHwnd = $process.MainWindowHandle
            break
        }
        Start-Sleep -Milliseconds 200
    }
    $checks.MainWindowOpened = ($mainHwnd -ne [IntPtr]::Zero)
    if (-not $checks.MainWindowOpened) { throw '主窗口未在 35 秒内出现' }

    [void][ScarletUiSmokeWin32]::ShowWindow($mainHwnd, 9)
    [void][ScarletUiSmokeWin32]::MoveWindow($mainHwnd, 30, 20, 1550, 1030, $true)
    Start-Sleep -Milliseconds 800
    [void][ScarletUiSmokeWin32]::SetForegroundWindow($mainHwnd)
    Start-Sleep -Milliseconds 500

    # “游戏列表”是自绘 BevelButton；直接给比例坐标下的子窗口投递鼠标消息，避免被前台窗口拦截。
    [void](Click-WindowAtRatio $mainHwnd 0.729 0.206)

    $deadline = (Get-Date).AddSeconds(20)
    while ((Get-Date) -lt $deadline) {
        $lvHwnd = [ScarletUiSmokeWin32]::FindListView($mainHwnd)
        if ($lvHwnd -ne [IntPtr]::Zero) {
            $count = [ScarletUiSmokeWin32]::ItemCount($lvHwnd)
            if ($count -gt 0) { break }
        }
        Start-Sleep -Milliseconds 200
    }
    $itemCount = [ScarletUiSmokeWin32]::ItemCount($lvHwnd)
    $checks.GameListViewOpened = ($lvHwnd -ne [IntPtr]::Zero -and $itemCount -gt 0)
    $checks.ItemCount = [int]$itemCount
    if (-not $checks.GameListViewOpened) { throw '游戏清单 ListView 未打开或没有数据' }

    # -RunScan 在启动 UI 前走图形界面.ps1 -ScanOnce 无头模式，避免自绘按钮消息和前台窗口遮挡影响。

    Start-Sleep -Milliseconds 500
    [ScarletUiSmokeWin32]::ClickListViewClient($lvHwnd, 244, 15)
    Start-Sleep -Milliseconds 800
    Save-WindowBitmap -Handle $mainHwnd -Path $mainShot
    Save-WindowBitmap -Handle $lvHwnd -Path $rowShot -ClientOnly

    $rowBmp = New-Object System.Drawing.Bitmap($rowShot)
    try {
        # 与当前暖彩主题 $C_PANEL_HI = 54,41,58 对齐。
        $colorStats = Get-RowColorStats $rowBmp ([System.Drawing.Color]::FromArgb(54, 41, 58))
    } finally {
        $rowBmp.Dispose()
    }
    $checks.SelectedThemeBackground = ($colorStats.ExpectedRatio -ge 0.25 -and $colorStats.BlueRatio -le 0.02)

    # 悬停到第三行，触发一次热跟踪重绘并留图；文字是否消失由选中绘制异常/人工图复核。
    $hoverPoint = New-Object ScarletUiSmokeWin32+POINT
    $hoverPoint.X = 40
    $hoverPoint.Y = 108
    [void][ScarletUiSmokeWin32]::ClientToScreen($lvHwnd, [ref]$hoverPoint)
    [void][ScarletUiSmokeWin32]::SetCursorPos($hoverPoint.X, $hoverPoint.Y)
    Start-Sleep -Milliseconds 700
    Save-WindowBitmap -Handle $lvHwnd -Path $hoverShot -ClientOnly
    $checks.HoverScreenshotSaved = (Test-Path -LiteralPath $hoverShot)

    if ($Full) {
        # 筛选标签：标签上的数字必须和点击后 ListView 实际行数一致。
        [void][ScarletUiSmokeWin32]::SetForegroundWindow($mainHwnd)
        Start-Sleep -Milliseconds 300
        $filterNames = @('全部', '待翻译', '已汉化', '未检测', '抽不了')
        $filterOk = $true
        foreach ($fname in $filterNames) {
            $chip = [ScarletUiSmokeWin32]::FindLabelByPrefix($mainHwnd, $fname)
            if ($chip -eq [IntPtr]::Zero) {
                $filterOk = $false
                $extendedInfo.Filters += [pscustomobject]@{ Name = $fname; Expected = -1; Actual = -1; Found = $false }
                continue
            }
            $chipText = Get-WindowText $chip
            $m = [regex]::Match($chipText, '(\d+)\s*$')
            $expected = if ($m.Success) { [int]$m.Groups[1].Value } else { -1 }
            [ScarletUiSmokeWin32]::ClickWindow($chip)
            $countOk = Wait-ListViewCount $lvHwnd $expected 6000
            $actual = [ScarletUiSmokeWin32]::ItemCount($lvHwnd)
            if (-not $countOk) { $filterOk = $false }
            $extendedInfo.Filters += [pscustomobject]@{
                Name = $fname; Expected = $expected; Actual = $actual; Found = $true; Pass = $countOk
            }
            if ($fname -eq '待翻译') {
                Start-Sleep -Milliseconds 300
                Save-WindowBitmap -Handle $mainHwnd -Path $filterShot
            }
        }
        $checks.FilterCountsMatch = $filterOk

        # 搜索：精确编号 A5726 应只剩 1 行；清空后恢复当前“全部”筛选的行数。
        # 这个行数不能写死：清单条目会增删（这里曾写死 102，清单缩到 62 条后
        # 搜索和滚动两项必然等不到目标行数而恒挂）。点完「全部」按实际行数取基准。
        $allExpected = 0
        $allChip = [ScarletUiSmokeWin32]::FindLabelByPrefix($mainHwnd, '全部')
        if ($allChip -ne [IntPtr]::Zero) {
            [ScarletUiSmokeWin32]::ClickWindow($allChip)
            $allDeadline = (Get-Date).AddSeconds(6)
            while ((Get-Date) -lt $allDeadline) {
                Start-Sleep -Milliseconds 200
                $c0 = [ScarletUiSmokeWin32]::ItemCount($lvHwnd)
                if ($c0 -gt 0) { $allExpected = $c0; break }
            }
            [void](Wait-ListViewCount $lvHwnd $allExpected 6000)
        }
        $editHwnd = [ScarletUiSmokeWin32]::FindSearchEditNearList($mainHwnd, $lvHwnd)
        $searchOk = $false
        if ($editHwnd -ne [IntPtr]::Zero) {
            [ScarletUiSmokeWin32]::SetText($editHwnd, $extendedInfo.SearchKeyword)
            $searchOk = Wait-ListViewCount $lvHwnd 1 5000
            $extendedInfo.SearchCount = [ScarletUiSmokeWin32]::ItemCount($lvHwnd)
            Start-Sleep -Milliseconds 300
            Save-WindowBitmap -Handle $mainHwnd -Path $searchShot
            [ScarletUiSmokeWin32]::SetText($editHwnd, '')
            $clearOk = Wait-ListViewCount $lvHwnd $allExpected 6000
            $searchOk = $searchOk -and $clearOk
        }
        $checks.SearchFilterWorks = $searchOk

        # 悬停 ToolTip：原生 tooltip 是独立顶层窗口，需要截屏而不是只 PrintWindow 主窗。
        [ScarletUiSmokeWin32]::EnsureVisible($lvHwnd, 0)
        Start-Sleep -Milliseconds 300
        $tipPoint = Get-ListViewClientPoint $lvHwnd 42 15
        [void][ScarletUiSmokeWin32]::SetCursorPos($tipPoint.X, $tipPoint.Y)
        Start-Sleep -Milliseconds 120
        [void][ScarletUiSmokeWin32]::SetCursorPos(($tipPoint.X + 1), $tipPoint.Y)
        $tipWin = $null
        for ($i = 0; $i -lt 24; $i++) {
            Start-Sleep -Milliseconds 150
            $topWins = [ScarletUiSmokeWin32]::EnumTopWindows([uint32]$process.Id)
            $tipWin = $topWins | Where-Object { $_.ClassName -match 'tooltip' } | Select-Object -First 1
            if ($null -ne $tipWin) { break }
        }
        if ($null -ne $tipWin) {
            $extendedInfo.TooltipClass = $tipWin.ClassName
            $extendedInfo.TooltipText = $tipWin.Title
        }
        $checks.TooltipShowsDetails = ($null -ne $tipWin)
        Get-MainScreenShot $mainHwnd $tipShot

        # 右键菜单：只验证菜单能弹出并截图，不点击任何会启动游戏/写文件的菜单项。
        # 自绘 ToolStrip 在这台机器上可能落成普通 WindowsForms 窗口类，因此用“新出现的大弹出窗”判断。
        $rowPoint = Get-ListViewClientPoint $lvHwnd 244 15
        $beforeMenuHandles = @([ScarletUiSmokeWin32]::EnumTopWindows([uint32]$process.Id) | ForEach-Object { $_.Handle })
        [ScarletUiSmokeWin32]::PhysicalRightClick($rowPoint.X, $rowPoint.Y)
        $menuWin = $null
        $menuWins = @()
        for ($i = 0; $i -lt 20; $i++) {
            Start-Sleep -Milliseconds 150
            $menuWins = @([ScarletUiSmokeWin32]::EnumTopWindows())
            $menuWin = $menuWins | Where-Object {
                $w = $_
                $w.ProcessId -eq [uint32]$process.Id -and
                ($beforeMenuHandles -notcontains $w.Handle) -and
                $w.ClassName -notmatch 'tooltip' -and
                (($w.Rect.Right - $w.Rect.Left) -gt 120) -and
                (($w.Rect.Bottom - $w.Rect.Top) -gt 150)
            } | Select-Object -First 1
            if ($null -ne $menuWin) { break }
        }
        if ($null -ne $menuWin) { $extendedInfo.ContextMenuClass = $menuWin.ClassName }
        $extendedInfo.DiagnosticWindows = @(
            $menuWins |
                Where-Object { $_.ProcessId -eq [uint32]$process.Id } |
                ForEach-Object { [pscustomobject]@{ Class = $_.ClassName; Title = $_.Title } }
        )
        $checks.ContextMenuOpens = ($null -ne $menuWin)
        Get-MainScreenShot $mainHwnd $menuShot
        [ScarletUiSmokeWin32]::SendEscape()
        Start-Sleep -Milliseconds 400

        # 滚动/封面懒加载：只验证滚动后列表仍存活、行数不丢，并保留截图供人工看封面。
        $wheelPoint = Get-ListViewClientPoint $lvHwnd 500 220
        [void][ScarletUiSmokeWin32]::SetCursorPos($wheelPoint.X, $wheelPoint.Y)
        Start-Sleep -Milliseconds 200
        [ScarletUiSmokeWin32]::MouseWheel(-480)
        Start-Sleep -Milliseconds 2500
        Save-WindowBitmap -Handle $lvHwnd -Path $scrollShot -ClientOnly
        $extendedInfo.ScrollCount = [ScarletUiSmokeWin32]::ItemCount($lvHwnd)
        $checks.ScrollRedrawStable = (
            [ScarletUiSmokeWin32]::IsWindow($lvHwnd) -and
            $extendedInfo.ScrollCount -eq $allExpected -and
            (Test-Path -LiteralPath $scrollShot)
        )
        [ScarletUiSmokeWin32]::EnsureVisible($lvHwnd, 0)
        Start-Sleep -Milliseconds 300
    }

    $backHwnd = [ScarletUiSmokeWin32]::FindButtonByText($mainHwnd, '返回主菜单')
    $backGeometryOk = $false
    if ($backHwnd -ne [IntPtr]::Zero) {
        $backRect = [ScarletUiSmokeWin32]::RectOf($backHwnd)
        $mainRect = [ScarletUiSmokeWin32]::RectOf($mainHwnd)
        $backW = $backRect.Right - $backRect.Left
        $backH = $backRect.Bottom - $backRect.Top
        $mainW = $mainRect.Right - $mainRect.Left
        $mainH = $mainRect.Bottom - $mainRect.Top
        $backGeometryOk = (
            $backW -ge 110 -and $backH -ge 30 -and
            ($backRect.Left - $mainRect.Left) -gt [int]($mainW * 0.55) -and
            ($mainRect.Bottom - $backRect.Bottom) -le [int]($mainH * 0.10) + 30
        )
    }
    $checks.BackButtonUnified = ($backHwnd -ne [IntPtr]::Zero -and $backGeometryOk)

    if ($backHwnd -ne [IntPtr]::Zero) {
        [ScarletUiSmokeWin32]::ClickButtonMessage($backHwnd)
        Start-Sleep -Milliseconds 1200
    }
    $listGone = $false
    if ($lvHwnd -ne [IntPtr]::Zero) { $listGone = -not [ScarletUiSmokeWin32]::IsWindow($lvHwnd) }
    $checks.BackButtonClosesPage = $listGone
} catch {
    $errors += $_.Exception.ToString()
    $checks.Exception = $_.Exception.Message
    try {
        if ($mainHwnd -ne [IntPtr]::Zero) {
            $failShot = Join-Path $archiveDir '失败现场.png'
            Save-WindowBitmap -Handle $mainHwnd -Path $failShot
        }
    } catch { }
} finally {
    if (-not $KeepOpen -and $null -ne $process) {
        try {
            $process.Refresh()
            if (-not $process.HasExited -and $mainHwnd -ne [IntPtr]::Zero) {
                [void][ScarletUiSmokeWin32]::PostMessage($mainHwnd, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
                if (-not $process.WaitForExit(3000)) { Stop-Process -Id $process.Id -Force }
            } elseif (-not $process.HasExited) {
                Stop-Process -Id $process.Id -Force
            }
        } catch { }
    }
}

$required = @(
    'MainWindowOpened',
    'GameListViewOpened',
    'SelectedThemeBackground',
    'HoverScreenshotSaved',
    'BackButtonUnified',
    'BackButtonClosesPage'
)
if ($Full) {
    $required += @(
        'FilterCountsMatch',
        'SearchFilterWorks',
        'TooltipShowsDetails',
        'ContextMenuOpens',
        'ScrollRedrawStable'
    )
}
if ($RunScan) { $required += 'ScanCompleted' }
$failed = @($required | Where-Object { -not $checks.Contains($_) -or $checks[$_] -ne $true })
$pass = ($failed.Count -eq 0 -and $errors.Count -eq 0)

$result = [ordered]@{
    Time = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    Pass = $pass
    Mode = 'BlackBoxWin32'
    AppExe = $AppExe
    ArchiveDir = $archiveDir
    ItemCount = if ($checks.Contains('ItemCount')) { $checks.ItemCount } else { 0 }
    ColorStats = $colorStats
    Extended = if ($Full) { $extendedInfo } else { $null }
    Scan = if ($RunScan) { $scanInfo } else { $null }
    FailedChecks = $failed
    Errors = $errors
    Checks = $checks
    Screenshots = @(
        $mainShot, $rowShot, $hoverShot,
        $(if ($Full) { $filterShot }),
        $(if ($Full) { $searchShot }),
        $(if ($Full) { $tipShot }),
        $(if ($Full) { $menuShot }),
        $(if ($Full) { $scrollShot }),
        $(if ($RunScan) { $scanShot })
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }
}
$json = $result | ConvertTo-Json -Depth 8
$resultPath = Join-Path $archiveDir 'ui_smoke_result.json'
[System.IO.File]::WriteAllText($resultPath, $json, (New-Object System.Text.UTF8Encoding($true)))
$latestPath = Join-Path $outRoot 'ui_smoke_latest.json'
[System.IO.File]::WriteAllText($latestPath, $json, (New-Object System.Text.UTF8Encoding($true)))

Write-Host ''
if ($pass) {
    Write-Host "UI_SMOKE_PASS: $archiveDir" -ForegroundColor Green
    exit 0
} else {
    Write-Host "UI_SMOKE_FAIL: $archiveDir" -ForegroundColor Red
    Write-Host ("失败项: " + ($failed -join ', ')) -ForegroundColor Red
    if ($errors.Count) { $errors | ForEach-Object { Write-Host $_ -ForegroundColor Red } }
    exit 1
}
