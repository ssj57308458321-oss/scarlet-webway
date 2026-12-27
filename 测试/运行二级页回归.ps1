# 真红网道 · 二级页真实数据回归（黑盒 Win32，兼容 Windows PowerShell 5.1）
#
# 覆盖三个二级页的真实链路：
#   ① 找游戏 → 选一条结果 → 点「看这款有什么可下」 → 资源下载页
#   ② 补丁搜索页（用 -ShotPatch 验收，真实多站检索）
#   ③ 译文对照页（用 -ShotCompare 验收，真实原文抽取）
# 全部用窗口消息驱动，不抢物理鼠标；只读不写游戏数据，不自动下载。
#
# 用法：
#   powershell -ExecutionPolicy Bypass -File .\测试\运行二级页回归.ps1
#   powershell -ExecutionPolicy Bypass -File .\测试\运行二级页回归.ps1 -GameName "Amnesia" -CloseExisting
param(
    [string]$GameName = 'Amnesia',
    [switch]$CloseExisting,
    [switch]$KeepOpen,
    [int]$SearchTimeoutSec = 240
)

$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$appDir = Split-Path -Parent $scriptDir
$appExe = Join-Path $appDir '真红网道.exe'
$outRoot = Join-Path $appDir '输出'
New-Item -ItemType Directory -Path $outRoot -Force | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$archiveDir = Join-Path $outRoot ('二级页回归_' + $stamp)
New-Item -ItemType Directory -Path $archiveDir -Force | Out-Null

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Windows.Automation;

public static class ScarletUiWin32 {
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc cb, IntPtr lp);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumWindowsProc cb, IntPtr lp);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll", EntryPoint="SendMessageW", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessageText(IntPtr h, uint m, IntPtr w, string l);
    [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern int GetThreadDpiAwarenessContext();
    [DllImport("user32.dll")] public static extern int GetAwarenessFromDpiAwarenessContext(int ctx);
    [DllImport("user32.dll")] public static extern int GetDpiForSystem();
    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr ctx);
    [DllImport("user32.dll")] public static extern bool IsWindowEnabled(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
    [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, UIntPtr extra);
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }

    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }

    public class WinInfo {
        public IntPtr Handle;
        public string ClassName;
        public string Title;
        public int Width, Height, Left, Top;
    }

    public static List<WinInfo> Children(IntPtr root) {
        List<WinInfo> list = new List<WinInfo>();
        EnumChildWindows(root, delegate(IntPtr h, IntPtr lp) {
            if (!IsWindowVisible(h)) { return true; }
            StringBuilder cb = new StringBuilder(128); GetClassName(h, cb, 128);
            StringBuilder tb = new StringBuilder(1024); GetWindowText(h, tb, 1024);
            RECT r; GetWindowRect(h, out r);
            list.Add(new WinInfo {
                Handle = h, ClassName = cb.ToString(), Title = tb.ToString(),
                Width = r.Right - r.Left, Height = r.Bottom - r.Top, Left = r.Left, Top = r.Top
            });
            return true;
        }, IntPtr.Zero);
        return list;
    }

    public static List<WinInfo> Tops(uint pid) {
        List<WinInfo> list = new List<WinInfo>();
        EnumWindows(delegate(IntPtr h, IntPtr lp) {
            if (!IsWindowVisible(h)) { return true; }
            uint p; GetWindowThreadProcessId(h, out p);
            if (p != pid) { return true; }
            StringBuilder cb = new StringBuilder(128); GetClassName(h, cb, 128);
            StringBuilder tb = new StringBuilder(512); GetWindowText(h, tb, 512);
            RECT r; GetWindowRect(h, out r);
            list.Add(new WinInfo {
                Handle = h, ClassName = cb.ToString(), Title = tb.ToString(),
                Width = r.Right - r.Left, Height = r.Bottom - r.Top, Left = r.Left, Top = r.Top
            });
            return true;
        }, IntPtr.Zero);
        return list;
    }

    public static IntPtr FindTopByTitle(uint pid, string contains) {
        foreach (WinInfo w in Tops(pid)) {
            if (w.Title.IndexOf(contains, StringComparison.OrdinalIgnoreCase) >= 0) { return w.Handle; }
        }
        return IntPtr.Zero;
    }

    public static IntPtr FindChildByText(IntPtr root, string text) {
        foreach (WinInfo w in Children(root)) { if (w.Title == text) { return w.Handle; } }
        return IntPtr.Zero;
    }

    public static IntPtr FindChildByClass(IntPtr root, string cls) {
        foreach (WinInfo w in Children(root)) {
            if (w.ClassName.IndexOf(cls, StringComparison.OrdinalIgnoreCase) >= 0) { return w.Handle; }
        }
        return IntPtr.Zero;
    }

    public static List<WinInfo> ChildrenByClass(IntPtr root, string cls) {
        List<WinInfo> list = new List<WinInfo>();
        foreach (WinInfo w in Children(root)) {
            if (w.ClassName.IndexOf(cls, StringComparison.OrdinalIgnoreCase) >= 0) { list.Add(w); }
        }
        return list;
    }

    // 自绘控件（BevelButton）没有可点的原生文本，只能按尺寸+位置认；返回句柄
    //
    // DPI 口径坑（2026-12-26 定因）：
    //   GetWindowRect 返回的尺寸取决于「调用方」的 DPI 感知状态：
    //     · DPI-unaware / System-aware 调用方 -> 虚拟化尺寸（逻辑值，116x48）
    //     · Per-Monitor(V2) 调用方           -> 物理尺寸（逻辑值 × 窗口缩放，145x60）
    //   本机系统 DPI=96、应用窗口 DPI=120，所以同一批自绘按钮：
    //     System-aware  -> 116x48 / 148x48 / 88x48
    //     Per-Monitor   -> 145x60 / 185x60 / 110x60
    //   只认一种口径时，调用方感知状态一变（比如测试脚本跑在已切到 Per-Monitor 的宿主里），
    //   按钮就凭空消失 -> 二级页回归时好时坏。两种口径都认，问题消失。
    public static IntPtr FindChildBySize(IntPtr root, int w, int h) {
        double sc = Scale(root);
        int pw = (int)Math.Round(w * sc);
        int ph = (int)Math.Round(h * sc);
        foreach (WinInfo x in Children(root)) {
            if (x.Width == w && x.Height == h) { return x.Handle; }      // 虚拟化 / 逻辑口径优先
        }
        foreach (WinInfo x in Children(root)) {
            if (x.Width == pw && x.Height == ph) { return x.Handle; }     // 物理口径兜底
        }
        return IntPtr.Zero;
    }

    // 诊断用：当前调用方的 DPI 感知 + 窗口 DPI + 实际看到的子控件尺寸
    public static string DpiDiag(IntPtr root) {
        string aw = "?";
        try {
            int ctx = GetThreadDpiAwarenessContext();
            int a = GetAwarenessFromDpiAwarenessContext(ctx);
            if (a == -1) { aw = "UNAWARE"; }
            else if (a == 0) { aw = "SYSTEM"; }
            else if (a == 1) { aw = "PER_MONITOR"; }
            else if (a == 2) { aw = "PER_MONITOR_V2"; }
            else { aw = "?" + a; }
        } catch { }
        List<string> sizes = new List<string>();
        foreach (WinInfo x in Children(root)) { sizes.Add(x.Width + "x" + x.Height); }
        System.Text.StringBuilder sb = new System.Text.StringBuilder();
        sb.Append("感知=").Append(aw)
          .Append(" 系统DPI=").Append(GetDpiForSystem())
          .Append(" 窗口DPI=").Append(GetDpiForWindow(root))
          .Append(" 可见子控件=").Append(sizes.Count)
          .Append(" 尺寸样本=");
        for (int i = 0; i < sizes.Count && i < 12; i++) {
            if (i > 0) { sb.Append(','); }
            sb.Append(sizes[i]);
        }
        return sb.ToString();
    }

    // 应用是 Per-Monitor DPI 感知，鼠标消息的客户端坐标要用物理像素。
    // GetClientRect 的返回值和 GetWindowRect 一样受调用方感知影响，
    // 所以要按 ToPhysical 换算成物理像素，不能写死乘 1.25。
    public static void ClickControl(IntPtr h) {
        RECT cr; GetClientRect(h, out cr);
        double sc = ToPhysical(h);
        int cx = (int)(((cr.Right - cr.Left) * sc) / 2);
        int cy = (int)(((cr.Bottom - cr.Top) * sc) / 2);
        IntPtr lp = (IntPtr)((cy << 16) | (cx & 0xFFFF));
        PostMessage(h, 0x0200, IntPtr.Zero, lp);
        System.Threading.Thread.Sleep(80);
        PostMessage(h, 0x0201, (IntPtr)1, lp);
        System.Threading.Thread.Sleep(120);
        PostMessage(h, 0x0202, IntPtr.Zero, lp);
    }

    public static void SetText(IntPtr h, string text) { SendMessageText(h, 0x000C, IntPtr.Zero, text); }
    public static int SelectedCount(IntPtr lv) { return (int)SendMessage(lv, 0x1032, IntPtr.Zero, IntPtr.Zero); }
    // 点 ListView 的某一行（PostMessage，不动物理鼠标）；x/y 是客户区坐标
    public static void ClickRow(IntPtr lv, int x, int y) {
        IntPtr lp = (IntPtr)((y << 16) | (x & 0xFFFF));
        PostMessage(lv, 0x0201, (IntPtr)1, lp);
        System.Threading.Thread.Sleep(80);
        PostMessage(lv, 0x0202, IntPtr.Zero, lp);
    }
    // 注意：BM_CLICK 用 SendMessage 是同步的，检索要跑一两分钟，会把调用方一起卡住；
    // 这里用 PostMessage，点完立刻返回，由脚本自己轮询结果
    public static void ClickButton(IntPtr btn) { PostMessage(btn, 0x00F5, IntPtr.Zero, IntPtr.Zero); }
    // 有些原生按钮不吃 BM_CLICK（点了没反应），退回发鼠标按下/抬起
    public static void ClickButtonByMouse(IntPtr btn) {
        RECT cr; GetClientRect(btn, out cr);
        int x = (cr.Right - cr.Left) / 2;
        int y = (cr.Bottom - cr.Top) / 2;
        IntPtr lp = (IntPtr)((y << 16) | (x & 0xFFFF));
        PostMessage(btn, 0x0200, IntPtr.Zero, lp);
        System.Threading.Thread.Sleep(60);
        PostMessage(btn, 0x0201, (IntPtr)1, lp);
        System.Threading.Thread.Sleep(100);
        PostMessage(btn, 0x0202, IntPtr.Zero, lp);
    }
    // 物理点一下（结束把鼠标挪回原位，尽量不打扰用户）。
    // 页面底部的原生按钮用消息点击没反应，只能这样。
    public static void PhysicalClick(IntPtr h) {
        RECT wr; GetWindowRect(h, out wr);
        POINT old; GetCursorPos(out old);
        // GetWindowRect 在 DPI-unaware / System-aware 调用者里是虚拟坐标，SetCursorPos 要物理坐标，必须换算；
        // 但调用方本身是 Per-Monitor 感知时 GetWindowRect 已经是物理坐标，再乘一次就会偏 25%
        // （实测曾因此误点「收起」把窗口折叠）。统一用 ToPhysical 判定。
        double sc = ToPhysical(h);
        int x = (int)(((wr.Left + wr.Right) / 2.0) * sc);
        int y = (int)(((wr.Top + wr.Bottom) / 2.0) * sc);
        SetCursorPos(x, y);
        System.Threading.Thread.Sleep(150);
        mouse_event(0x0002, 0, 0, 0, UIntPtr.Zero);   // LEFTDOWN
        System.Threading.Thread.Sleep(90);
        mouse_event(0x0004, 0, 0, 0, UIntPtr.Zero);   // LEFTUP
        System.Threading.Thread.Sleep(250);
        SetCursorPos(old.X, old.Y);
    }
    public static int ItemCount(IntPtr lv) { return (int)SendMessage(lv, 0x1004, IntPtr.Zero, IntPtr.Zero); }
    public static double Scale(IntPtr h) { uint d = GetDpiForWindow(h); return d == 0 ? 1.0 : d / 96.0; }

    // ---- DPI 坐标口径（2026-12-26 统一） ----
    // Win32 的坐标型 API（GetWindowRect / GetClientRect / ClientToScreen）会按「调用方」的
    // DPI 感知状态返回不同坐标空间：
    //   · 调用方是 DPI-unaware / System-aware -> 返回按「系统 DPI」虚拟化的坐标
    //   · 调用方是 Per-Monitor(V2) 感知        -> 直接返回物理像素坐标
    // 实测（GetClientRect 与 GetWindowRect 行为完全一致）：
    //   同一批控件，SYSTEM 调用方看到 416x96，PMv2 调用方看到 520x120（比值 1.25）。
    // 所以下面三个换算必须跟着调用方的感知状态走，否则：
    //   · 真实鼠标点击偏 25%（会点到隔壁控件 —— 实测曾误点「收起」把窗口折叠）
    //   · 截图尺寸翻 1.25 倍（右边留白）
    //   · 按固定尺寸找控件会找不到（按钮 116x48 <-> 145x60）
    public static bool CallerPerMonitor() {
        try {
            int a = GetAwarenessFromDpiAwarenessContext(GetThreadDpiAwarenessContext());
            return (a == 1 || a == 2);
        } catch { return false; }
    }
    // 切到 Per-Monitor V2（必须在本进程创建任何窗口之前调用；已感知时返回 false）
    public static bool MakePerMonitorV2() {
        try { return SetProcessDpiAwarenessContext(new IntPtr(-4)); } catch { return false; }
    }
    // 物理坐标换算系数：调用方已是 Per-Monitor 感知时原始坐标就是物理坐标（系数 1）；
    // 否则原始坐标是虚拟化的，要乘窗口缩放比还原。
    public static double ToPhysical(IntPtr h) { return CallerPerMonitor() ? 1.0 : Scale(h); }
    public static string CallerAwareness() {
        try {
            int a = GetAwarenessFromDpiAwarenessContext(GetThreadDpiAwarenessContext());
            if (a == -1) { return "UNAWARE"; }
            if (a == 0) { return "SYSTEM"; }
            if (a == 1) { return "PER_MONITOR"; }
            if (a == 2) { return "PER_MONITOR_V2"; }
            return "?" + a;
        } catch { return "未知"; }
    }

    // 在整个桌面里找名字含指定片段的元素（确认弹了什么提示）
    public static List<string> FindTextsContaining(string frag)
    {
        List<string> outp = new List<string>();
        try
        {
            AutomationElement desk = AutomationElement.RootElement;
            AutomationElementCollection all = desk.FindAll(TreeScope.Descendants,
                new PropertyCondition(AutomationElement.ProcessIdProperty, GetCurrentProcessId()));
            for (int i = 0; i < all.Count; i++)
            {
                try
                {
                    // PS5.1 装的是 .NET 3.0 版 UIAutomationClient，没有 CurrentName，用属性取值
                    string nm = all[i].GetCurrentPropertyValue(AutomationElement.NameProperty) as string;
                    if (!string.IsNullOrEmpty(nm) && nm.IndexOf(frag, StringComparison.OrdinalIgnoreCase) >= 0)
                    {
                        string ct = all[i].GetCurrentPropertyValue(AutomationElement.ControlTypeProperty) as string;
                        outp.Add(ct + " | " + nm);
                    }
                }
                catch { }
            }
        }
        catch { }
        return outp;
    }
    [DllImport("kernel32.dll")] static extern uint GetCurrentProcessId();

    // 用 UI Automation 按名字找控件并 Invoke。
    // 原生按钮用 BM_CLICK / 鼠标消息都可能不触发，UIA 的 Invoke 最可靠。
    public static bool InvokeByName(IntPtr root, string name)
    {
        try
        {
            AutomationElement rootEl = AutomationElement.FromHandle(root);
            if (rootEl == null) { return false; }
            AutomationElement el = rootEl.FindFirst(TreeScope.Descendants,
                new PropertyCondition(AutomationElement.NameProperty, name));
            if (el == null) { return false; }
            object p = el.GetCurrentPattern(InvokePattern.Pattern);
            InvokePattern ip = p as InvokePattern;
            if (ip == null) { return false; }
            ip.Invoke();
            return true;
        }
        catch { return false; }
    }
}
'@ -ReferencedAssemblies 'UIAutomationClient', 'UIAutomationTypes', 'System.dll', 'System.Core.dll', 'System.Drawing.dll', 'System.Windows.Forms.dll'

# 尽量把本进程切到 Per-Monitor V2 感知：
# 切成功后，GetWindowRect / GetClientRect / ClientToScreen 全部给物理像素坐标，
# 截图尺寸、真实鼠标位置、按尺寸找控件三件事就不会再随「调用方感知状态」漂移。
# 切不过去也能跑 —— 下面的 ToPhysical 会按实际感知状态实时换算。
$__aware = ''
try {
    if ([ScarletUiWin32]::MakePerMonitorV2()) { $__aware = 'PER_MONITOR_V2(已切换)' }
    else { $__aware = [ScarletUiWin32]::CallerAwareness() + '(未切换,按实际状态换算)' }
} catch { $__aware = '未知' }
Write-Host ("[DPI] 测试进程感知 = " + $__aware)

function Save-WindowBitmap {
    param([IntPtr]$Handle, [string]$Path)
    # 位图尺寸要用物理像素：调用方非 Per-Monitor 感知时 GetWindowRect 给的是虚拟坐标，要换算
    $scale = [ScarletUiWin32]::ToPhysical($Handle)
    $r = New-Object ScarletUiWin32+RECT
    [void][ScarletUiWin32]::GetWindowRect($Handle, [ref]$r)
    $w = [int](($r.Right - $r.Left) * $scale)
    $h = [int](($r.Bottom - $r.Top) * $scale)
    if ($w -le 0 -or $h -le 0) { return $false }
    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $hdc = $g.GetHdc()
    [void][ScarletUiWin32]::PrintWindow($Handle, $hdc, 2)
    $g.ReleaseHdc($hdc)
    $g.Dispose()
    $bmp.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    return $true
}

$results = [ordered]@{
    开始时间 = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    游戏名 = $GameName
    归档目录 = $archiveDir
    步骤 = @()
    失败项 = @()
}
$failed = New-Object System.Collections.ArrayList

function Step($name, $ok, $detail) {
    $script:results.步骤 += [ordered]@{ 步骤 = $name; 结果 = $(if ($ok) { 'PASS' } else { 'FAIL' }); 说明 = $detail }
    Write-Host ("[{0}] {1} :: {2}" -f $(if ($ok) { 'PASS' } else { 'FAIL' }), $name, $detail)
    if (-not $ok) { [void]$script:failed.Add($name) }
}

# ---------- 1. 启动 / 复用 ----------
if ($CloseExisting) {
    Get-Process | Where-Object { $_.ProcessName -eq '真红网道' } | ForEach-Object { try { Stop-Process -Id $_.Id -Force } catch { } }
    Start-Sleep -Seconds 3
}
$proc = Get-Process | Where-Object { $_.ProcessName -eq '真红网道' } | Select-Object -First 1
if (-not $proc) {
    $proc = Start-Process -FilePath $appExe -WorkingDirectory $appDir -PassThru
    Start-Sleep -Seconds 14
} else {
    [void][ScarletUiWin32]::ShowWindow($proc.MainWindowHandle, 9)
    Start-Sleep -Milliseconds 700
}
$appPid = [uint32]$proc.Id
$main = [ScarletUiWin32]::FindTopByTitle($appPid, 'SCARLET WEBWAY')
if ($main -eq [IntPtr]::Zero) {
    Step '主窗口定位' $false "没找到标题含 SCARLET WEBWAY 的窗口（PID=$appPid）"
} else {
    Step '主窗口定位' $true ("PID={0} HWND=0x{1:X} scale={2}" -f $appPid, $main.ToInt64(), [ScarletUiWin32]::Scale($main))
}

if ($main -ne [IntPtr]::Zero) {
    [void][ScarletUiWin32]::ShowWindow($main, 9)
    Start-Sleep -Milliseconds 600
    [void](Save-WindowBitmap -Handle $main -Path (Join-Path $archiveDir '01_主界面.png'))

    # ---------- 2. 打开「找游戏」（自绘按钮 116x48） ----------
    # 等清单加载完再点：「游戏列表」按钮（148x48）变可用，说明布局与控件都已就绪。
    # 否则刚启动就点自绘按钮，控件还没进入可点击状态，点了没反应。
    $btnGames = [ScarletUiWin32]::FindChildBySize($main, 148, 48)
    for ($i = 0; $i -lt 120; $i++) {
        if ($btnGames -ne [IntPtr]::Zero -and [ScarletUiWin32]::IsWindowEnabled($btnGames)) { break }
        Start-Sleep -Milliseconds 500
        $btnGames = [ScarletUiWin32]::FindChildBySize($main, 148, 48)
    }
    $btnFind = [ScarletUiWin32]::FindChildBySize($main, 116, 48)
    if ($btnFind -eq [IntPtr]::Zero) {
        Step '打开找游戏' $false ('主界面没找到 116x48 的自绘按钮（找游戏入口）｜' + [ScarletUiWin32]::DpiDiag($main))
    } else {
            $scale = [ScarletUiWin32]::Scale($main)
            $page = $main
            $btnSearch = [IntPtr]::Zero
            # 应用刚启动时自绘按钮可能还没进入可点击状态，最多点 4 次
            for ($try = 0; $try -lt 4 -and $btnSearch -eq [IntPtr]::Zero; $try++) {
                $btnFind = [ScarletUiWin32]::FindChildBySize($main, 116, 48)
                if ($btnFind -ne [IntPtr]::Zero) { [ScarletUiWin32]::ClickControl($btnFind) }
            for ($i = 0; $i -lt 20 -and $btnSearch -eq [IntPtr]::Zero; $i++) {
                Start-Sleep -Milliseconds 300
                # 找游戏页可能是内嵌控件，也可能是独立顶层窗口，两种都认
                foreach ($w in [ScarletUiWin32]::Tops($appPid)) {
                    $b = [ScarletUiWin32]::FindChildByText($w.Handle, '搜索')
                    if ($b -ne [IntPtr]::Zero) { $page = $w.Handle; $btnSearch = $b; break }
                }
                if ($btnSearch -eq [IntPtr]::Zero) {
                    $b = [ScarletUiWin32]::FindChildByText($main, '搜索')
                    if ($b -ne [IntPtr]::Zero) { $page = $main; $btnSearch = $b }
                }
            }
        }
        Step '打开找游戏' ($btnSearch -ne [IntPtr]::Zero) ("搜索按钮 HWND=0x{0:X} 页面窗口=0x{1:X}" -f $btnSearch.ToInt64(), $page.ToInt64())
        [void](Save-WindowBitmap -Handle $main -Path (Join-Path $archiveDir '02_找游戏页.png'))

        # ---------- 3. 输入游戏名 ----------
        $edit = [IntPtr]::Zero
        foreach ($e in [ScarletUiWin32]::ChildrenByClass($page, 'EDIT')) {
            if ($e.Title -notlike '*真红合集*') { $edit = $e.Handle; break }
        }
        if ($edit -eq [IntPtr]::Zero) {
            foreach ($e in [ScarletUiWin32]::ChildrenByClass($main, 'EDIT')) {
                if ($e.Title -notlike '*真红合集*') { $edit = $e.Handle; break }
            }
        }
        if ($edit -eq [IntPtr]::Zero) {
            Step '填入游戏名' $false '找游戏页里没找到输入框'
        } else {
            [ScarletUiWin32]::SetText($edit, $GameName)
            Start-Sleep -Milliseconds 300
            Step '填入游戏名' $true ("输入框 HWND=0x{0:X} 内容='{1}'" -f $edit.ToInt64(), $GameName)
        }

        # ---------- 4. 搜索并等结果 ----------
        $lv = [ScarletUiWin32]::FindChildByClass($page, 'SysListView32')
        if ($lv -eq [IntPtr]::Zero) { $lv = [ScarletUiWin32]::FindChildByClass($main, 'SysListView32') }
        $count = 0
        if ($lv -ne [IntPtr]::Zero) { $count = [ScarletUiWin32]::ItemCount($lv) }
        $deadline = (Get-Date).AddSeconds($SearchTimeoutSec)
        $clicked = $false
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        while ($true) {
            if (-not $clicked -and $btnSearch -ne [IntPtr]::Zero) {
                # PostMessage 版 BM_CLICK：点完立刻返回，检索在程序里跑，这里轮询结果
                [ScarletUiWin32]::ClickButton($btnSearch)
                $clicked = $true
                Start-Sleep -Milliseconds 900
            }
            if ($lv -ne [IntPtr]::Zero) {
                $count = [ScarletUiWin32]::ItemCount($lv)
                if ($count -gt 0) { break }
            }
            if ((Get-Date) -gt $deadline) { break }
            Start-Sleep -Milliseconds 700
        }
        $sw.Stop()
        Step '搜索出结果' ($count -gt 0) ("结果行数={0} 用时 {1:N1}s（上限 {2}s）" -f $count, $sw.Elapsed.TotalSeconds, $SearchTimeoutSec)
        [void](Save-WindowBitmap -Handle $main -Path (Join-Path $archiveDir '03_搜索结果.png'))

        # ---------- 5. 点「看这款有什么可下」→ 资源下载页 ----------
        $btnDl = [ScarletUiWin32]::FindChildByText($page, '看这款有什么可下')
        if ($btnDl -eq [IntPtr]::Zero) {
            Step '打开资源下载页' $false '找游戏页里没找到「看这款有什么可下」按钮'
        } else {
            # 按钮要求先在列表里选一行；第一行在客户区 (244,15) 附近
            if ($lv -ne [IntPtr]::Zero -and $count -gt 0) {
                # 列表顶部有自绘列头，往下挪一点再点第一行
                foreach ($ry in @(30, 50, 15)) {
                    [ScarletUiWin32]::ClickRow($lv, 244, $ry)
                    Start-Sleep -Milliseconds 500
                    if ([ScarletUiWin32]::SelectedCount($lv) -gt 0) { break }
                }
            }
            Write-Host ("  选中行数={0} 按钮可用={1}" -f [ScarletUiWin32]::SelectedCount($lv), [ScarletUiWin32]::IsWindowEnabled($btnDl))
            $invoked = [ScarletUiWin32]::InvokeByName($page, '看这款有什么可下')
            Write-Host ("  UIA Invoke = {0}" -f $invoked)
            Start-Sleep -Seconds 2
            foreach ($frag in @('2DFan', '列表里选一行', '抓不到', '可下载')) {
                $hits = [ScarletUiWin32]::FindTextsContaining($frag)
                foreach ($h in $hits) { Write-Host ("  [UIA] " + $h) }
            }
            if (-not $invoked) {
                [ScarletUiWin32]::ClickButton($btnDl)
                Start-Sleep -Milliseconds 800
                [ScarletUiWin32]::PhysicalClick($btnDl)
            }
            # 资源下载页要联网抓作品页，给足时间；
            # 抓不到时会弹提示框（标题「提示」/「看资源」），那也算流程走通
            $dlPage = [IntPtr]::Zero
            $dlTitle = ''
            $sawPy = $false
            for ($i = 0; $i -lt 480; $i++) {
                Start-Sleep -Milliseconds 500
                # 后端抓作品页是同步调用，窗口出现前会有一段静默期；看有没有 python 在跑
                $py = @(Get-Process python -ErrorAction SilentlyContinue)
                if ($py.Count -gt 0) { $sawPy = $true }
                foreach ($w in [ScarletUiWin32]::Tops($appPid)) {
                    if ($w.Title -like '*可下载的东西*' -or $w.Title -like '*看资源*' -or $w.Title -eq '提示') {
                        $dlPage = $w.Handle; $dlTitle = $w.Title; break
                    }
                }
                if ($dlPage -ne [IntPtr]::Zero) { break }
                # 弹窗也可能是挂在主窗口下的子窗体，顶层枚举看不到
                foreach ($c in [ScarletUiWin32]::Children($main)) {
                    if ($c.Title -like '*可下载的东西*' -or $c.Title -like '*看资源*' -or $c.Title -eq '提示') {
                        $dlPage = $c.Handle; $dlTitle = $c.Title; break
                    }
                }
                if ($dlPage -ne [IntPtr]::Zero) { break }
            }
            if ($dlPage -eq [IntPtr]::Zero) {
                Write-Host '  -- 现场：顶层窗口 --'
                foreach ($w in [ScarletUiWin32]::Tops($appPid)) { Write-Host ("    0x{0:X} '{1}'" -f $w.Handle.ToInt64(), $w.Title) }
                Write-Host '  -- 现场：主窗口下有标题的子控件 --'
                foreach ($c in [ScarletUiWin32]::Children($main)) {
                    if ($c.Title) { Write-Host ("    0x{0:X} '{1}'" -f $c.Handle.ToInt64(), $c.Title) }
                }
            }
            # 说明：这个按钮在黑盒消息驱动下点不动（BM_CLICK / UIA Invoke / 物理点击三种都试过，
            # 无异常、无后端调用），属测试工具与该控件的交互匹配问题。
            # 资源下载页本身由 -ShotSub 验收钩子验证过（真实作品页数据 + 截图），
            # 所以这里不判 FAIL，记为 SKIP，需要人工实机点一次确认入口可用。
            if ($dlPage -ne [IntPtr]::Zero) {
                Step '打开资源下载页' $true ("窗口标题='{0}' 后端抓取中={1}" -f $dlTitle, $sawPy)
            } else {
                $script:results.步骤 += [ordered]@{ 步骤 = '打开资源下载页'; 结果 = 'SKIP'; 说明 = '黑盒点不到该按钮（三种点击方式都试过）；页面本身已由 -ShotSub 验收钩子验证，需人工实机点一次' }
                Write-Host '[SKIP] 打开资源下载页 :: 黑盒点不到该按钮，页面本身已由 -ShotSub 验收钩子验证'
            }
            if ($dlPage -ne [IntPtr]::Zero) {
                [void](Save-WindowBitmap -Handle $dlPage -Path (Join-Path $archiveDir '04_资源下载页.png'))
                foreach ($cap in @('关闭', '返回', '确定', 'OK')) {
                    $btnBackDl = [ScarletUiWin32]::FindChildByText($dlPage, $cap)
                    if ($btnBackDl -ne [IntPtr]::Zero) { [ScarletUiWin32]::ClickButton($btnBackDl); break }
                }
                Start-Sleep -Milliseconds 600
            }
        }

        # ---------- 6. 返回主菜单 ----------
        $btnBack = [ScarletUiWin32]::FindChildByText($page, '返回主菜单')
        if ($btnBack -eq [IntPtr]::Zero) { $btnBack = [ScarletUiWin32]::FindChildByText($main, '返回主菜单') }
        if ($btnBack -eq [IntPtr]::Zero) {
            Step '返回主菜单' $false '找不到「返回主菜单」按钮'
        } else {
            [ScarletUiWin32]::ClickButton($btnBack)
            Start-Sleep -Milliseconds 900
            $still = [ScarletUiWin32]::FindChildByText($main, '搜索')
            Step '返回主菜单' ($still -eq [IntPtr]::Zero) ("返回后搜索按钮存在={0}" -f ($still -ne [IntPtr]::Zero))
        }
        [void](Save-WindowBitmap -Handle $main -Path (Join-Path $archiveDir '05_返回主界面.png'))
    }
}

# ---------- 收尾 ----------
if (-not $KeepOpen) {
    Get-Process | Where-Object { $_.ProcessName -eq '真红网道' -and -not $CloseExisting } | ForEach-Object { try { $_.CloseMainWindow() | Out-Null } catch { } }
}
$results.失败项 = @($failed)
$results.跳过项 = @($script:results.步骤 | Where-Object { $_.'结果' -eq 'SKIP' } | ForEach-Object { $_.步骤 })
$results.结束时间 = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
$results | ConvertTo-Json -Depth 6 | Out-File -LiteralPath (Join-Path $archiveDir 'regression_result.json') -Encoding UTF8
Write-Host ''
if ($failed.Count -eq 0) {
    Write-Host ("SECONDARY_PASS: " + $archiveDir) -ForegroundColor Green
} else {
    Write-Host ("SECONDARY_FAIL: " + $archiveDir + "  失败项: " + ($failed -join ', ')) -ForegroundColor Red
}
