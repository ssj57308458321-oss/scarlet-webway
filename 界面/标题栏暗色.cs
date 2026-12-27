using System;
using System.Runtime.InteropServices;

namespace Scarlet
{
    public static class Native
    {
        [DllImport("dwmapi.dll", PreserveSig = true)]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);

        public static void DarkTitle(IntPtr hwnd)
        {
            try
            {
                int v = 1;
                if (DwmSetWindowAttribute(hwnd, 20, ref v, 4) != 0)
                    DwmSetWindowAttribute(hwnd, 19, ref v, 4);
            }
            catch { }
        }

        [DllImport("user32.dll")]
        public static extern IntPtr SendMessage(IntPtr hWnd, int msg, IntPtr wParam, IntPtr lParam);
        public static void Redraw(IntPtr hwnd) { SendMessage(hwnd, 0x000F, IntPtr.Zero, IntPtr.Zero); }

        [DllImport("user32.dll")]
        private static extern bool RedrawWindow(IntPtr hwnd, IntPtr hdcUpdate, IntPtr hRgnUpdate, uint flags);
        [DllImport("user32.dll")]
        private static extern bool EnumChildWindows(IntPtr hwndParent, EnumProcDelegate lpEnumFunc, IntPtr lParam);
        private delegate bool EnumProcDelegate(IntPtr hwnd, IntPtr lParam);

        // 整棵控件树一次性重绘：
        // WinForms 里每个控件都是独立 HWND、各自一块后备存储，
        // 父窗口画完并不代表子控件画完，窗口一露脸就会看到没画过的白块一块块补齐。
        // RDW_ALLCHILDREN 把子控件一起算进去，RDW_UPDATENOW 让这一轮画完再返回，
        // 于是「露脸」和「画完」之间不再隔着几百毫秒。
        public static bool RedrawTree(IntPtr hwnd)
        {
            const uint RDW_INVALIDATE = 0x0001;
            const uint RDW_ALLCHILDREN = 0x0080;
            const uint RDW_UPDATENOW = 0x0100;
            if (hwnd == IntPtr.Zero) return false;
            try
            {
                bool ok = RedrawWindow(hwnd, IntPtr.Zero, IntPtr.Zero,
                    RDW_INVALIDATE | RDW_ALLCHILDREN | RDW_UPDATENOW);
                // 子控件各自是独立 HWND、各自一块后备存储，再逐个同步刷一次
                EnumChildWindows(hwnd, delegate(IntPtr child, IntPtr p)
                {
                    try { RedrawWindow(child, IntPtr.Zero, IntPtr.Zero, RDW_INVALIDATE | RDW_UPDATENOW); }
                    catch { }
                    return true;
                }, IntPtr.Zero);
                return ok;
            }
            catch { return false; }
        }

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern IntPtr FindWindow(string cls, string title);
        [DllImport("user32.dll")]
        private static extern bool SetForegroundWindow(IntPtr h);
        [DllImport("user32.dll")]
        private static extern bool ShowWindow(IntPtr h, int cmd);

        // DWMWA_CLOAK = 13（注意不是 17，17 会被 DWM 判成 E_INVALIDARG）
        // 把窗口「藏」起来 —— 对用户完全不可见，但 HWND 依然存在，
        // 依然会收到 WM_PAINT、依然会正常绘制。
        // 正好用来做「先画完再露脸」：窗口一创建就 cloak，画完整棵树之后才解除，
        // 用户看到的第一个画面就是完整界面，中间没有白块、没有半成品。
        // （离屏方案行不通：完全在屏幕外的窗口，Windows 根本不投递 WM_PAINT，
        //   实测挪回屏幕时子控件还是一片空白。）
        public static int Cloak(IntPtr hwnd, bool cloak)
        {
            if (hwnd == IntPtr.Zero) return -1;
            try
            {
                int v = cloak ? 1 : 0;
                return DwmSetWindowAttribute(hwnd, 13, ref v, 4);
            }
            catch { return -2; }
        }

        [DllImport("user32.dll")]
        private static extern bool InvalidateRect(IntPtr hwnd, IntPtr rect, bool erase);
        [DllImport("user32.dll")]
        private static extern bool UpdateWindow(IntPtr hwnd);

        [StructLayout(LayoutKind.Sequential)]
        private struct CLIENTRECT { public int Left, Top, Right, Bottom; }

        [DllImport("user32.dll")]
        private static extern bool GetClientRect(IntPtr hwnd, out CLIENTRECT r);

        // 让 WinForms 的 ClientSize 缓存立刻对齐「真实客户区」。
        //
        // 这个程序是无框窗口（FormBorderStyle=None），但 Chrome 又手动把 WS_THICKFRAME
        // 加回了窗口样式，好保留拖边缩放。结果客户区比窗口小一圈（实测窗口 1550x1030、
        // 客户区 1534x1014，每边吃掉 8px）。
        // WinForms 只在收到 WM_SIZE 时才把真实客户区写回 ClientSize，而这条 WM_SIZE
        // 要等窗口真正显示之后才来 —— 于是露脸前 Layout-All 是按旧尺寸排的版，
        // 露脸后 Resize 事件 + 60ms 节流器又整窗重排一次，用户看到的就是
        // 「界面刚出来又缩了一截、整屏重画一遍」。
        // 这里按真实客户区补发一条 WM_SIZE（SIZE_RESTORED），缓存当场对齐，
        // 露脸之前就能把最终版排好、画完。
        public static string SyncClientSize(IntPtr hwnd)
        {
            if (hwnd == IntPtr.Zero) return "0x0";
            try
            {
                CLIENTRECT c;
                if (!GetClientRect(hwnd, out c)) return "0x0";
                int w = c.Right - c.Left;
                int h = c.Bottom - c.Top;
                if (w <= 0 || h <= 0) return "0x0";
                IntPtr lp = (IntPtr)((h << 16) | (w & 0xFFFF));
                SendMessage(hwnd, 0x0005, IntPtr.Zero, lp);   // WM_SIZE / SIZE_RESTORED
                return w + "x" + h;
            }
            catch { return "0x0"; }
        }

        // 逐个子控件同步绘制一遍。
        // RedrawWindow(..., RDW_ALLCHILDREN | RDW_UPDATENOW) 实测画不到子控件
        // （子控件没有 update region，RedrawWindow 不会给它们发 WM_PAINT）；
        // 换成「先 InvalidateRect 造出 update region，再 UpdateWindow 立刻发 WM_PAINT」，
        // 才能保证每个子控件此刻真的画完了 —— 整个过程在同一个消息回合内完成，
        // 中间不会让 DWM 合成出半成品。
        public static int SyncPaintTree(IntPtr hwnd)
        {
            if (hwnd == IntPtr.Zero) return 0;
            int n = 0;
            try
            {
                InvalidateRect(hwnd, IntPtr.Zero, true);
                UpdateWindow(hwnd);
                n++;
                EnumChildWindows(hwnd, delegate(IntPtr child, IntPtr p)
                {
                    try
                    {
                        InvalidateRect(child, IntPtr.Zero, true);
                        UpdateWindow(child);
                        n++;
                    }
                    catch { }
                    return true;
                }, IntPtr.Zero);
            }
            catch { }
            return n;
        }

        // 已经有同样标题的窗口就把它提到前面，返回 true
        public static bool ActivateByTitle(string title)
        {
            IntPtr h = FindWindow(null, title);
            if (h == IntPtr.Zero) return false;
            ShowWindow(h, 9);
            SetForegroundWindow(h);
            return true;
        }

        [DllImport("user32.dll")]
        private static extern bool SetProcessDpiAwarenessContext(IntPtr ctx);
        [DllImport("user32.dll")]
        private static extern uint GetDpiForSystem();

        // 声明 Per-Monitor V2：界面按物理像素绘制，不再被系统拉伸变糊
        public static bool DpiAware()
        {
            try { return SetProcessDpiAwarenessContext(new IntPtr(-4)); }
            catch { return false; }
        }

        // 当前系统 DPI；失败时按 96（100%）处理
        public static int GetDpi()
        {
            try
            {
                uint d = GetDpiForSystem();
                if (d >= 72 && d <= 480) return (int)d;
            }
            catch { }
            return 96;
        }
    }
}