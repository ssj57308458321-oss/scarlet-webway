using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace Scarlet
{
    // 抹掉系统标题栏（客户区顶到窗口边），但保留 Sizable 边框：拖动/缩放/贴边/圆角阴影都还在
    public class Chrome : NativeWindow
    {
        const int WM_NCCALCSIZE = 0x0083;
        const int WM_NCHITTEST = 0x0084;
        const int WM_ENTERSIZEMOVE = 0x0231;
        const int WM_EXITSIZEMOVE = 0x0232;
        const int HTCLIENT = 1, HTLEFT = 10, HTRIGHT = 11, HTTOP = 12, HTTOPLEFT = 13, HTTOPRIGHT = 14;
        const int HTBOTTOM = 15, HTBOTTOMLEFT = 16, HTBOTTOMRIGHT = 17;

        [StructLayout(LayoutKind.Sequential)]
        struct RECT { public int Left, Top, Right, Bottom; }

        Form _f;

        // 缩放/拖动开始与结束（松手）回调：用于缩放时暂停动画、松手补一次整窗布局
        public Action ResizeStartCallback;
        public Action ResizeEndCallback;

        [DllImport("user32.dll")]
        static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, int flags);

        public Chrome(Form f)
        {
            _f = f;
            if (f.IsHandleCreated) Hook(f.Handle);
            else f.HandleCreated += delegate { Hook(_f.Handle); };
            f.FormClosed += delegate { ReleaseHandle(); };
        }

        [DllImport("user32.dll")]
        static extern int GetWindowLong(IntPtr h, int idx);
        [DllImport("user32.dll")]
        static extern int SetWindowLong(IntPtr h, int idx, int val);

        void Hook(IntPtr h)
        {
            AssignHandle(h);
            // BorderStyle=None 会丢掉缩放/贴边能力，这里把 THICKFRAME 加回样式（不画标题栏，只保留可缩放）
            int style = GetWindowLong(h, -16);
            style |= 0x00040000;   // WS_THICKFRAME
            style |= 0x00020000;   // WS_MINIMIZEBOX
            style |= 0x00010000;   // WS_MAXIMIZEBOX
            style |= 0x00080000;   // WS_SYSMENU
            SetWindowLong(h, -16, style);
            SetWindowPos(h, IntPtr.Zero, 0, 0, 0, 0,
                0x0020 | 0x0001 | 0x0002 | 0x0004 | 0x0010);
        }

        protected override void WndProc(ref Message m)
        {
            // 进入/退出「拖拽缩放」循环：缩放期间停动画、松手再统一布局，避免每帧重排+重绘卡顿
            if (m.Msg == WM_ENTERSIZEMOVE)
            {
                if (ResizeStartCallback != null) { try { ResizeStartCallback(); } catch { } }
                base.WndProc(ref m);
                return;
            }
            if (m.Msg == WM_EXITSIZEMOVE)
            {
                base.WndProc(ref m);
                if (ResizeEndCallback != null) { try { ResizeEndCallback(); } catch { } }
                return;
            }

            // 无边框窗口：客户区即整个窗口，不需要 NCCALCSIZE 处理
            if (m.Msg == WM_NCHITTEST)
            {
                long lp = m.LParam.ToInt64();
                Point sp = new Point((short)(lp & 0xFFFF), (short)((lp >> 16) & 0xFFFF));
                Point p = _f.PointToClient(sp);
                int csW = _f.ClientSize.Width, csH = _f.ClientSize.Height;
                if (_f.WindowState == FormWindowState.Normal)
                {
                    int g = (int)(9 * (_f.DeviceDpi / 96f));
                    bool l = p.X <= g, r = p.X >= csW - g, t = p.Y <= g, b = p.Y >= csH - g;
                    if (l && t) { m.Result = (IntPtr)HTTOPLEFT; return; }
                    if (r && t) { m.Result = (IntPtr)HTTOPRIGHT; return; }
                    if (l && b) { m.Result = (IntPtr)HTBOTTOMLEFT; return; }
                    if (r && b) { m.Result = (IntPtr)HTBOTTOMRIGHT; return; }
                    if (l) { m.Result = (IntPtr)HTLEFT; return; }
                    if (r) { m.Result = (IntPtr)HTRIGHT; return; }
                    if (t) { m.Result = (IntPtr)HTTOP; return; }
                    if (b) { m.Result = (IntPtr)HTBOTTOM; return; }
                }
                m.Result = (IntPtr)HTCLIENT;
                return;
            }
            base.WndProc(ref m);
        }
    }

    // 自绘标题栏：四色徽标 + 标题 + 最小化/最大化/关闭
    public class TitleBar : Control
    {
        public Color Bg = Color.FromArgb(23, 20, 37);
        public Color Line = Color.FromArgb(58, 52, 86);
        public Color Gold = Color.FromArgb(199, 178, 255);
        public Color Ink = Color.FromArgb(233, 231, 246);
        public Color Dim = Color.FromArgb(159, 153, 183);
        public Color HoverBg = Color.FromArgb(39, 33, 61);
        public Color CloseHot = Color.FromArgb(216, 96, 176);
        public Color[] LogoColors = new Color[] {
            Color.FromArgb(96, 196, 255), Color.FromArgb(150, 124, 255),
            Color.FromArgb(216, 96, 176), Color.FromArgb(120, 210, 180)
        };
        public string Title = "真红网道";
        public string SubTitle = "SCARLET WEBWAY";
        public int BtnWidth = 46;

        int _hot = -1;
        int _pressed = -1;

        [DllImport("user32.dll")] static extern bool ReleaseCapture();
        [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr wp, IntPtr lp);

        public TitleBar()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer |
                     ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            Cursor = Cursors.Default;
        }

        float Dsc { get { return DeviceDpi / 96f; } }

        Rectangle BtnRect(int i)
        {
            int bw = (int)(BtnWidth * Dsc);
            return new Rectangle(Width - bw * (3 - i), 0, bw, Height);
        }

        int HitBtn(Point p)
        {
            for (int i = 0; i < 3; i++) if (BtnRect(i).Contains(p)) return i;
            return -1;
        }

        protected override void OnParentChanged(EventArgs e)
        {
            base.OnParentChanged(e);
            Form f = FindForm();
            if (f != null) f.Resize += delegate { Invalidate(); };
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            float d = Dsc;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;

            using (SolidBrush sb = new SolidBrush(Bg)) g.FillRectangle(sb, ClientRectangle);

            // 四色微标
            Color[] cs = LogoColors;
            for (int k = 0; k < 4; k++)
            {
                float cx = (15 + k * 9) * d, cy = Height / 2f;
                PointF[] pts = {
                    new PointF(cx, cy - 4 * d), new PointF(cx + 3 * d, cy),
                    new PointF(cx, cy + 4 * d), new PointF(cx - 3 * d, cy)
                };
                using (SolidBrush sb2 = new SolidBrush(cs[k])) g.FillPolygon(sb2, pts);
            }

            // 标题
            float x = 58 * d;
            StringFormat sf = new StringFormat(StringFormat.GenericTypographic);
            sf.FormatFlags |= StringFormatFlags.NoWrap;
            using (Font f1 = new Font("Microsoft YaHei UI", 10.5f))
            using (Font f2 = new Font("Microsoft YaHei UI", 8f))
            using (SolidBrush bInk = new SolidBrush(Ink))
            using (SolidBrush bGold = new SolidBrush(Gold))
            using (SolidBrush bDim = new SolidBrush(Dim))
            {
                SizeF s1 = g.MeasureString(Title, f1, PointF.Empty, sf);
                using (SolidBrush bSh = new SolidBrush(Color.FromArgb(130, 0, 0, 0)))
                    g.DrawString(Title, f1, bSh, x + 1.1f * d, (Height - s1.Height) / 2f, sf);
                g.DrawString(Title, f1, bInk, x, (Height - s1.Height) / 2f - 1 * d, sf);
                x += s1.Width + 8 * d;
                g.DrawString("/", f1, bGold, x, (Height - s1.Height) / 2f - 1 * d, sf);
                x += g.MeasureString("/", f1, PointF.Empty, sf).Width + 8 * d;
                SizeF s2 = g.MeasureString(SubTitle, f2, PointF.Empty, sf);
                g.DrawString(SubTitle, f2, bDim, x, (Height - s2.Height) / 2f + 1 * d, sf);
            }
            sf.Dispose();

            // 右侧按钮
            for (int i = 0; i < 3; i++)
            {
                Rectangle r = BtnRect(i);
                bool hot = (_hot == i);
                if (hot)
                {
                    Color hb = (i == 2) ? CloseHot : HoverBg;
                    using (SolidBrush sb = new SolidBrush(hb)) g.FillRectangle(sb, r);
                }
                Color ink = (hot && i == 2) ? Color.FromArgb(250, 250, 252) : Dim;
                using (Pen p = new Pen(ink, 1f))
                {
                    float cx = r.X + r.Width / 2f, cy = r.Y + r.Height / 2f;
                    float s = 5f * d;
                    if (i == 0)
                    {
                        g.DrawLine(p, cx - s, cy + 1 * d, cx + s, cy + 1 * d);
                    }
                    else if (i == 1)
                    {
                        Form f = FindForm();
                        bool max = (f != null && f.WindowState == FormWindowState.Maximized);
                        if (max)
                        {
                            g.DrawRectangle(p, cx - s - 1 * d, cy - s + 1 * d, s * 2 - 2 * d, s * 2 - 2 * d);
                            g.DrawRectangle(p, cx - s + 1 * d, cy - s - 1 * d, s * 2 - 2 * d, s * 2 - 2 * d);
                        }
                        else
                        {
                            g.DrawRectangle(p, cx - s, cy - s, s * 2 - 1 * d, s * 2 - 1 * d);
                        }
                    }
                    else
                    {
                        g.DrawLine(p, cx - s + 1 * d, cy - s + 1 * d, cx + s - 1 * d, cy + s - 1 * d);
                        g.DrawLine(p, cx + s - 1 * d, cy - s + 1 * d, cx - s + 1 * d, cy + s - 1 * d);
                    }
                }
            }

            using (Pen pl = new Pen(Line, 1f)) g.DrawLine(pl, 0, Height - 1, Width, Height - 1);
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            int h = HitBtn(e.Location);
            if (h != _hot)
            {
                _hot = h;
                Cursor = (h >= 0) ? Cursors.Hand : Cursors.Default;
                Invalidate();
            }
            base.OnMouseMove(e);
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            if (_hot != -1) { _hot = -1; Cursor = Cursors.Default; Invalidate(); }
            base.OnMouseLeave(e);
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            Form f = FindForm();
            if (e.Button == MouseButtons.Left && f != null)
            {
                _pressed = HitBtn(e.Location);
                if (_pressed < 0)
                {
                    ReleaseCapture();
                    SendMessage(f.Handle, 0x00A1, (IntPtr)2, IntPtr.Zero);   // WM_NCLBUTTONDOWN / HTCAPTION
                }
            }
            base.OnMouseDown(e);
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            Form f = FindForm();
            int idx = _pressed;
            _pressed = -1;
            if (idx >= 0 && f != null && HitBtn(e.Location) == idx)
            {
                if (idx == 0) f.WindowState = FormWindowState.Minimized;
                else if (idx == 1)
                {
                    f.WindowState = (f.WindowState == FormWindowState.Maximized)
                        ? FormWindowState.Normal : FormWindowState.Maximized;
                    Invalidate();
                }
                else if (idx == 2) f.Close();
            }
            base.OnMouseUp(e);
        }

        protected override void OnMouseDoubleClick(MouseEventArgs e)
        {
            Form f = FindForm();
            if (f != null && HitBtn(e.Location) < 0 && e.Button == MouseButtons.Left)
            {
                f.WindowState = (f.WindowState == FormWindowState.Maximized)
                    ? FormWindowState.Normal : FormWindowState.Maximized;
                Invalidate();
            }
            base.OnMouseDoubleClick(e);
        }
    }
}
