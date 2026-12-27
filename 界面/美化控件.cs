using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Windows.Forms;
using System.Runtime.InteropServices;

namespace Scarlet
{
    public enum BtnIcon { None, Folder, Box, Cube, Play, List, Doc, Clean, Stop }

    // ---- 主题色容器：ps1 按当前皮肤主题注入，C# 各处读这里 ----
    public static class ThemePalette
    {
        public static Color ParentFallback = Color.FromArgb(17, 15, 27);
        public static Color EdgeFrame     = Color.FromArgb(58, 52, 86);
        public static Color EdgeDefault  = Color.FromArgb(58, 52, 86);
        public static Color EdgeActive    = Color.FromArgb(176, 70, 120);
        public static Color EdgeHover     = Color.FromArgb(120, 112, 160);
        public static Color ActiveDot     = Color.FromArgb(216, 96, 176);
        public static Color StatusIdle    = Color.FromArgb(238, 244, 250); // 右上角状态点：空闲态（白）
        // 主题滚动条：轨道 / 滑块 / 箭头（三态：常态、悬停、拖动）
        public static Color ScrollRail    = Color.FromArgb(58, 52, 86);
        public static Color ScrollThumb   = Color.FromArgb(120, 112, 128);
        public static Color ScrollThumbHot= Color.FromArgb(159, 153, 183);
        public static Color ScrollThumbAct= Color.FromArgb(226, 188, 112);
        public static Color ScrollArrow   = Color.FromArgb(138, 130, 148);
        public static Color ScrollArrowHot= Color.FromArgb(226, 188, 112);
        // 主题下拉选择器（ComboBox 替身）：字段底色/文字/描边 + 弹出层配色
        public static Color FieldBg      = Color.FromArgb(39, 33, 61);
        public static Color FieldText    = Color.FromArgb(233, 231, 246);
        public static Color FieldEdge    = Color.FromArgb(58, 52, 86);
        public static Color PopupBg      = Color.FromArgb(31, 27, 49);
        public static Color PopupText    = Color.FromArgb(233, 231, 246);
        public static Color PopupHotBg   = Color.FromArgb(48, 40, 72);
        public static Color PopupAccent  = Color.FromArgb(226, 188, 112);
        public static Color DisabledIndex = Color.FromArgb(130, 124, 150);
        public static Color ProgTrack     = Color.FromArgb(24, 21, 37);
        public static Color ProgBorder    = Color.FromArgb(58, 52, 86);
        public static Color ProgFill      = Color.FromArgb(150, 124, 255);
        public static Color ProgHighlight = Color.FromArgb(150, 210, 255);
        public static Color MenuSel       = Color.FromArgb(48, 40, 72);
        public static Color MenuBorder    = Color.FromArgb(58, 52, 86);
        public static Color MenuBg         = Color.FromArgb(24, 21, 37);
        public static Color MenuSep        = Color.FromArgb(44, 40, 66);
        public static Color MenuBar       = Color.FromArgb(150, 124, 255);
        public static Color MenuSelText   = Color.FromArgb(199, 178, 255);
        public static Color MenuText      = Color.FromArgb(233, 231, 246);
        public static Color MenuSelBg     = Color.FromArgb(48, 40, 72);
        public static Color BadgeBg       = Color.FromArgb(30, 16, 30);
        public static Color BadgeText     = Color.FromArgb(237, 233, 245);
        public static Color BadgeAccent   = Color.FromArgb(150, 124, 255);

        // ---- 二次元装饰（仅霓虹主题绘制；东方为 false，不画新装饰）----
        public static bool IsNeon        = true;
        public static Color DecorStar    = Color.FromArgb(199, 178, 255); // 星芒/角标主色（淡紫）
        public static Color DecorGem     = Color.FromArgb(96, 196, 255);   // 切面宝石高光（青）
        public static Color DecorAccent   = Color.FromArgb(216, 96, 176);  // 品红点缀（小宝石/爱心）

        // ---- 金属卡边线 / 高光锐线（ps1 按主题注入）----
        public static Color MetalEdgeLo  = Color.FromArgb(92, 70, 44);
        public static Color MetalHiLine  = Color.FromArgb(205, 255, 243, 226);
    }

    // ---- 立体按键（明日方舟式方砖 + 实体键帽厚度）----
    public class BevelButton : Control
    {
        public string TextMain = "";
        public string TextSub = "";
        public string Index = "";
        public BtnIcon Icon = BtnIcon.None;
        public FontFamily IconFamily = null;   // 图标字体族（私有加载，如 Lucide）
        public string IconGlyph = "";          // 图标字形，单字符；非空且 IconFamily 不为空时优先于 BtnIcon 手绘
        public FontFamily TextFamily = null;   // 文字字体族（空=沿用思源黑体/微软雅黑）
        public Color Face = Color.FromArgb(30, 27, 46);
        public Color Ink = Color.FromArgb(233, 231, 246);
        public Color SubInk = Color.FromArgb(159, 153, 183);
        public Color IndexInk = Color.FromArgb(199, 178, 255);
        public Color Accent = Color.Empty;   // 左侧强调条颜色（空=不画）
        public bool Hover = false;
        public bool Pressed = false;
        public bool Active = false;  // 运行中的那一个：整块提亮 + 底部亮条
        public bool SmallNotch = false;  // 小按钮也切右上角（与顶部输入槽/任务卡统一语言）
        public bool ShowChevron = false; // 小按钮右侧显示下拉箭头，并隐藏右上角装饰水晶
        public string GemTag = "";       // 功能标识：决定右上角水晶颜色（search/extract/structure/test/report/site/clean/stop/accel/skin/nav/output）
        public int Shift = 0;      // 按下时整体下沉像素
        private Timer _breathe;
        private double _phase;       // 呼吸相位（秒）

        public BevelButton()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            Cursor = Cursors.Hand;
            _breathe = new Timer();
            _breathe.Interval = 40;
            _breathe.Tick += delegate { _phase += 0.04; Invalidate(); };
            _breathe.Start();
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing && _breathe != null)
            {
                _breathe.Stop();
                _breathe.Dispose();
                _breathe = null;
            }
            base.Dispose(disposing);
        }

        protected override void OnMouseEnter(EventArgs e) { Hover = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { Hover = false; Pressed = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { if (e.Button == MouseButtons.Left) { Pressed = true; Invalidate(); } base.OnMouseDown(e); }
        protected override void OnMouseUp(MouseEventArgs e) { Pressed = false; Invalidate(); base.OnMouseUp(e); }
        protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }

        static Color Mix(Color a, Color b, double t)
        {
            return Color.FromArgb(
                (int)(a.R + (b.R - a.R) * t),
                (int)(a.G + (b.G - a.G) * t),
                (int)(a.B + (b.B - a.B) * t));
        }

        Font MakeTextFont(float size, bool bold)
        {
            // size 传进来时已经乘过 dsc，必须用像素单位；用 Point 会被 GDI+ 再按 DPI 放大一次（2K/200% 下字撑爆按钮）
            FontStyle st = bold ? FontStyle.Bold : FontStyle.Regular;
            if (TextFamily != null) return new Font(TextFamily, size, st, GraphicsUnit.Pixel);
            return new Font("思源黑体", size, st, GraphicsUnit.Pixel);
        }

        static GraphicsPath RoundRect(Rectangle r, int rad)
        {
            GraphicsPath p = new GraphicsPath();
            if (rad < 2 || r.Width < rad * 2 || r.Height < rad * 2) { p.AddRectangle(r); return p; }
            int d = rad * 2;
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        // 右上角切角的圆角矩形：任务卡的「卡片切角」形状
        static GraphicsPath NotchRect(Rectangle r, int rad, int notch)
        {
            GraphicsPath p = new GraphicsPath();
            if (notch < 4 || r.Width < notch * 3 || r.Height < notch * 2) return RoundRect(r, rad);
            int d = rad * 2;
            int nx = r.Right - notch, ny = r.Y + notch;
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddLine(r.X + rad, r.Y, nx, r.Y);
            p.AddLine(nx, r.Y, r.Right, ny);
            p.AddLine(r.Right, ny, r.Right, r.Bottom - rad);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        // 四角星芒（细长菱形正交叠加）
        static void DrawSparkle(Graphics g, int cx, int cy, int r, Color c)
        {
            if (r < 2) return;
            int q = Math.Max(1, r / 3);
            Point[] v = {
                new Point(cx, cy - r), new Point(cx + q, cy - q), new Point(cx + r, cy), new Point(cx + q, cy + q),
                new Point(cx, cy + r), new Point(cx - q, cy + q), new Point(cx - r, cy), new Point(cx - q, cy - q)
            };
            using (SolidBrush b = new SolidBrush(c)) g.FillPolygon(b, v);
        }

        // 单颗切面水晶（菱形切割 + 左上高光），背后带一层随呼吸明暗的柔光晕
        static void DrawCrystal(Graphics g, int cx, int cy, int r, Color col, float breathe)
        {
            if (r < 1) return;
            int hr = r + 3;
            Point[] hv = {
                new Point(cx, cy - hr), new Point(cx + hr, cy), new Point(cx, cy + hr), new Point(cx - hr, cy)
            };
            using (SolidBrush bhl = new SolidBrush(Color.FromArgb((int)(115 * breathe), col))) g.FillPolygon(bhl, hv);
            Point[] v = {
                new Point(cx, cy - r), new Point(cx + r, cy), new Point(cx, cy + r), new Point(cx - r, cy)
            };
            using (SolidBrush b = new SolidBrush(col)) g.FillPolygon(b, v);
            Point[] hl = { v[0], v[1], new Point(cx, cy) };
            using (SolidBrush bh = new SolidBrush(Color.FromArgb(170, 255, 255, 255))) g.FillPolygon(bh, hl);
        }

        // 三色水晶簇：左猩红 / 中暖金（主）/ 右青
        static void DrawGemCluster(Graphics g, int cx, int cy, float dsc, float breathe)
        {
            Color red  = Color.FromArgb(214, 76, 104);
            Color gold = Color.FromArgb(226, 188, 112);
            Color cyan = Color.FromArgb(122, 184, 190);
            int r = (int)(3 * dsc);
            DrawCrystal(g, cx - (int)(5 * dsc), cy + (int)(1 * dsc), r, red, breathe);
            DrawCrystal(g, cx, cy - (int)(1 * dsc), r + (int)(1 * dsc), gold, breathe);
            DrawCrystal(g, cx + (int)(5 * dsc), cy + (int)(1 * dsc), r, cyan, breathe);
        }

        // 功能标识 → 水晶配色（青=检索/导航，金=产出/皮肤，绿=结构/清理，猩红=运行/停止，紫=报告/站点）
        static Color GemColor(string tag)
        {
            switch (tag ?? "")
            {
                case "search":
                case "nav":      return Color.FromArgb(122, 184, 190);
                case "extract":
                case "output":
                case "skin":     return Color.FromArgb(226, 188, 112);
                case "structure":
                case "clean":    return Color.FromArgb(150, 200, 140);
                case "test":
                case "stop":
                case "accel":    return Color.FromArgb(214, 76, 104);
                case "report":
                case "site":     return Color.FromArgb(176, 120, 188);
                default:         return Color.FromArgb(159, 153, 183);
            }
        }

        // 霓虹主题大卡装饰：四角 L 形括号角标 + 右上功能色单颗水晶 + 左下星芒（东方主题不调用）
        static void DrawNeonDecor(Graphics g, Rectangle front, float dsc, string tag, float breathe)
        {
            int m = (int)(4 * dsc), L = (int)(13 * dsc);
            int x = front.X, y = front.Y, r = front.Right, b = front.Bottom;
            Color star = Color.FromArgb(185, ThemePalette.DecorStar);
            using (Pen p = new Pen(star, 1.4f))
            {
                g.DrawLine(p, x + m, y + m, x + m + L, y + m);
                g.DrawLine(p, x + m, y + m, x + m, y + m + L);
                g.DrawLine(p, r - m, y + m, r - m - L, y + m);
                g.DrawLine(p, r - m, y + m, r - m, y + m + L);
                g.DrawLine(p, x + m, b - m, x + m + L, b - m);
                g.DrawLine(p, x + m, b - m, x + m, b - m - L);
                g.DrawLine(p, r - m, b - m, r - m - L, b - m);
                g.DrawLine(p, r - m, b - m, r - m, b - m - L);
            }
            // 右上功能色单颗切面水晶
            int gc = (int)(5 * dsc);
            DrawCrystal(g, r - m - gc / 2, y + m + gc / 2, gc, GemColor(tag), breathe);
            // 左下猩红星芒点缀
            DrawSparkle(g, x + m + L + (int)(7 * dsc), b - m - (int)(5 * dsc), (int)(4 * dsc),
                Color.FromArgb(170, ThemePalette.DecorAccent));
        }

        // 小按钮（工具键/库卡按钮）右上角状态点：常驻，空闲=白、运行=红。
        // 只画状态点，不再在同处叠水晶装饰——装饰的柔光会盖住状态点（图标被上方图像遮挡）。
        static void DrawStatusDot(Graphics g, Rectangle front, float dsc, bool active, bool enabled, float breathe)
        {
            int r = (int)(3 * dsc);
            int cx = front.Right - (int)(10 * dsc);
            int cy = front.Y + (int)(6 * dsc);
            Color c = active ? ThemePalette.ActiveDot : ThemePalette.StatusIdle;
            if (!enabled) c = Color.FromArgb(120, c);
            int hr = r + (int)(2 * dsc);
            using (SolidBrush hg = new SolidBrush(Color.FromArgb((int)((active ? 105 : 46) * breathe), c)))
                g.FillEllipse(hg, cx - hr, cy - hr, hr * 2, hr * 2);
            using (SolidBrush sb = new SolidBrush(c))
                g.FillEllipse(sb, cx - r, cy - r, r * 2, r * 2);
            using (Pen pe = new Pen(Color.FromArgb(120, 18, 16, 24), 1f))
                g.DrawEllipse(pe, cx - r, cy - r, r * 2, r * 2);
        }

        // 功能色技能槽：深底菱形 + 功能色描边，内菱形淡功能色底；平面化，不做切面/星芒
        static void DrawDiamondSlot(Graphics g, int cx, int cy, int r, Color accent, bool hot, float breathe)
        {
            Point[] outer = {
                new Point(cx, cy - r), new Point(cx + r, cy), new Point(cx, cy + r), new Point(cx - r, cy)
            };
            Color slotCol = accent == Color.Empty ? ThemePalette.DecorStar : accent;
            // 外圈柔光晕：比槽大一圈的淡功能色菱形
            int hr = r + 8;
            Point[] halo = {
                new Point(cx, cy - hr), new Point(cx + hr, cy), new Point(cx, cy + hr), new Point(cx - hr, cy)
            };
            using (SolidBrush bh = new SolidBrush(Color.FromArgb((int)((hot ? 72 : 58) * breathe), slotCol))) g.FillPolygon(bh, halo);
            using (SolidBrush bo = new SolidBrush(Color.FromArgb(22, 16, 26))) g.FillPolygon(bo, outer);
            using (Pen po = new Pen(Color.FromArgb(hot ? 210 : 130, slotCol), 1.1f)) g.DrawPolygon(po, outer);
            int r2 = (int)(r * 0.70);
            Point[] inner = {
                new Point(cx, cy - r2), new Point(cx + r2, cy), new Point(cx, cy + r2), new Point(cx - r2, cy)
            };
            using (SolidBrush bi = new SolidBrush(Color.FromArgb(14, 10, 16))) g.FillPolygon(bi, inner);
            using (SolidBrush bt = new SolidBrush(Color.FromArgb(14, slotCol))) g.FillPolygon(bt, inner);
            using (Pen pi = new Pen(Color.FromArgb(hot ? 255 : 200, slotCol), 1.2f)) g.DrawPolygon(pi, inner);
        }

        // 卡顶内嵌分类签：右端切角，顶沿功能色线；文字取副标题英文
        static void DrawCategoryTab(Graphics g, Rectangle front, string label, Color accent, bool hot, float dsc)
        {
            if (string.IsNullOrEmpty(label)) return;
            int tx = front.X + (int)(28 * dsc);
            int ty = front.Y;
            int w = (int)(66 * dsc);
            int th = (int)(16 * dsc);
            int ex = tx + w;
            GraphicsPath p = new GraphicsPath();
            p.AddLine(tx, ty, ex - 6, ty);
            p.AddLine(ex - 6, ty, ex, ty + 6);
            p.AddLine(ex, ty + 6, ex, ty + th);
            p.AddLine(ex, ty + th, tx, ty + th);
            p.CloseFigure();
            using (LinearGradientBrush tlg = new LinearGradientBrush(
                new Point(tx, ty), new Point(tx, ty + th),
                Color.FromArgb(58, 44, 62), Color.FromArgb(38, 27, 42)))
                g.FillPath(tlg, p);
            int ta = hot ? 255 : 190;
            Color lineCol = accent == Color.Empty ? ThemePalette.DecorStar : accent;
            using (Pen pt = new Pen(Color.FromArgb(ta, lineCol), 1.4f))
                g.DrawLine(pt, tx, ty, ex - 6, ty);
            using (Pen pg = new Pen(Color.FromArgb((int)(ta * 0.5), 240, 196, 112), 1.0f))
                g.DrawLine(pg, ex - 6, ty, ex, ty + 6);
            using (Pen pd = new Pen(Color.FromArgb(70, 0, 0, 0), 1.0f))
                g.DrawLine(pd, tx + 1, ty + th, ex - 1, ty + th);
            using (SolidBrush tb = new SolidBrush(Color.FromArgb((int)(ta * 0.85), lineCol)))
            using (Font ft = new Font("Consolas", Math.Max(6.5f, 7f * dsc), FontStyle.Bold, GraphicsUnit.Pixel))
            {
                StringFormat sf = new StringFormat();
                sf.LineAlignment = StringAlignment.Center;
                g.DrawString(label, ft, tb, new RectangleF(tx + (int)(12 * dsc), ty, w - (int)(12 * dsc), th), sf);
            }
            p.Dispose();
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            try
            {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
            float dsc = g.DpiX / 96f;
            // 呼吸因子：0.5~1.0 平缓起伏，周期 2.0s；只压光晕明度，不做位移；钳到 [0,1] 防止负 alpha
            float breathe = 0.50f + 0.50f * (float)Math.Sin(_phase * Math.PI * 2.0 / 2.0);
            if (breathe < 0f) breathe = 0f;
            if (breathe > 1f) breathe = 1f;
            int w = Width, h = Height;
            Color parentBg = (Parent != null && Parent.BackColor.A == 255) ? Parent.BackColor : ThemePalette.ParentFallback;
            using (SolidBrush sb0 = new SolidBrush(parentBg)) g.FillRectangle(sb0, 0, 0, w, h);

            bool big = (h - 1) >= 72 * dsc;
            Rectangle front = big ? new Rectangle(5, 5, w - 11, h - 11) : new Rectangle(0, 0, w - 1, h - 1);
            if (big)
            {
                Rectangle frame = new Rectangle(front.X - 3, front.Y - 3, front.Width + 6, front.Height + 6);
                using (Pen pF = new Pen(ThemePalette.EdgeFrame, 1f))
                using (GraphicsPath fp = NotchRect(frame, 6, (int)(26 * dsc))) g.DrawPath(pF, fp);
            }
            GraphicsPath path = big ? NotchRect(front, 6, (int)(20 * dsc))
                                    : (SmallNotch ? NotchRect(front, 4, (int)(10 * dsc)) : RoundRect(front, 4));

            Color face = Face;
            if (!Enabled) face = Mix(Face, parentBg, 0.5);
            else if (Pressed) face = Mix(Face, Color.White, 0.12);
            else if (Active) face = Accent != Color.Empty ? Mix(Face, Accent, 0.24) : Mix(Face, Color.White, 0.04);
            else if (Hover) face = Mix(Face, Color.White, 0.06);

            // 三段纵向渐变（轻压反差，保留一点金属厚度）：顶微亮 / 中暗 / 底压暗
            RectangleF fb = path.GetBounds();
            Color faceTop = Mix(face, Color.White, 0.05);
            Color faceMid = Mix(face, Color.Black, 0.08);
            Color faceBot = Mix(face, Color.Black, 0.10);
            ColorBlend cb = new ColorBlend(3);
            cb.Colors = new Color[] { faceTop, faceMid, faceBot };
            cb.Positions = new float[] { 0f, 0.55f, 1f };
            using (LinearGradientBrush lg = new LinearGradientBrush(fb, faceTop, faceBot,
                System.Drawing.Drawing2D.LinearGradientMode.Vertical))
            {
                lg.InterpolationColors = cb;
                g.FillPath(lg, path);
            }
            // 顶部 1px 锐亮线 + 内侧向下窄柔光；去掉底部暖反光，只留一道很淡的内暗边
            Region oldClip = g.Clip;
            g.SetClip(path);
            using (SolidBrush h1 = new SolidBrush(Color.FromArgb(255, 248, 244)))
                g.FillRectangle(h1, front.X + 6, front.Y + 1, front.Width - 34, 1);
            using (LinearGradientBrush hlg = new LinearGradientBrush(
                new Point(front.X, front.Y + 2), new Point(front.X, front.Y + 7),
                Color.FromArgb((int)(40 * breathe), 248, 248, 252), Color.FromArgb(0, 248, 248, 252)))
                g.FillRectangle(hlg, front.X + 2, front.Y + 2, front.Width - 4, 5);
            using (SolidBrush dk = new SolidBrush(Color.FromArgb(30, 0, 0, 0)))
                g.FillRectangle(dk, front.X + 4, front.Bottom - 11, front.Width - 8, 1);
            g.Clip = oldClip;

            // 顶边白色荧光：贴近上沿的一道细白光，随呼吸起伏
            if (ThemePalette.IsNeon)
            {
                Color gw = Color.FromArgb(246, 246, 250);
                int ly = front.Y + 1;
                int[] alphas = { 25, 50, 90 };
                int[] heights = { 4, 3, 2 };
                int[] yOff = { -2, -1, 0 };
                for (int gi = 0; gi < 3; gi++)
                {
                    int ga = (int)(alphas[gi] * breathe);
                    using (SolidBrush bg = new SolidBrush(Color.FromArgb(ga, gw)))
                        g.FillRectangle(bg, front.X + 4, ly + yOff[gi], front.Width - 8, heights[gi]);
                }
            }

            if (Accent != Color.Empty)
            {
                Color ac = Accent;
                if (!Enabled) ac = Mix(Accent, parentBg, 0.55);
                else if (Active) ac = Mix(Accent, Color.White, 0.2);
                GraphicsPath bp = RoundRect(new Rectangle(front.X + 1, front.Y + (big ? 20 : 8), 2, front.Height - (big ? 40 : 16)), 1);
                using (SolidBrush sb = new SolidBrush(ac)) g.FillPath(sb, bp);
                bp.Dispose();

                // 底部功能色横条：常态 4px；Active/Hover 6px + 上方 11px 泛光
                Color acB = Enabled ? Accent : Mix(Accent, parentBg, 0.55);
                bool hot = Active || Hover;
                if (hot)
                {
                    using (LinearGradientBrush ag = new LinearGradientBrush(
                        new Point(front.X, front.Bottom - 18), new Point(front.X, front.Bottom - 7),
                        Color.FromArgb(0, acB), Color.FromArgb(95, acB)))
                        g.FillRectangle(ag, front.X + 1, front.Bottom - 18, front.Width - 2, 11);
                    using (SolidBrush ab = new SolidBrush(Color.FromArgb(255, acB)))
                        g.FillRectangle(ab, front.X + 1, front.Bottom - 7, front.Width - 1, 6);
                }
                else
                {
                    using (LinearGradientBrush ag = new LinearGradientBrush(
                        new Point(front.X, front.Bottom - 13), new Point(front.X, front.Bottom - 5),
                        Color.FromArgb(0, acB), Color.FromArgb((int)(82 * breathe), acB)))
                        g.FillRectangle(ag, front.X + 1, front.Bottom - 13, front.Width - 2, 8);
                    using (SolidBrush ab2 = new SolidBrush(Color.FromArgb(220, acB)))
                        g.FillRectangle(ab2, front.X + 1, front.Bottom - 5, front.Width - 1, 4);
                }
            }

            Color edge;
            float edgeW = 1f;
            if (!Enabled) edge = Mix(face, Color.White, 0.06);
            else if (Active) { edge = Accent != Color.Empty ? Accent : ThemePalette.EdgeActive; edgeW = 1.6f; }
            else if (Hover) edge = (Accent != Color.Empty) ? Mix(Accent, Color.White, 0.18) : ThemePalette.EdgeHover;
            else edge = ThemePalette.MetalEdgeLo;
            using (Pen pEdge = new Pen(edge, edgeW)) g.DrawPath(pEdge, path);

            // 外发光：常态一层淡轮廓光；悬停/激活多层提亮（明显档）
            if (ThemePalette.IsNeon)
            {
                if (Hover || Active || Pressed)
                {
                    Color glow = Active ? ThemePalette.DecorAccent : ThemePalette.DecorStar;
                    for (int gi = 4; gi >= 1; gi--)
                    {
                        Color ga = Color.FromArgb(34 / gi, glow);
                        using (Pen pg = new Pen(ga, gi * 2.2f)) g.DrawPath(pg, path);
                    }
                }
                else if (Enabled)
                {
                    using (Pen pg = new Pen(Color.FromArgb((int)(56 * breathe), ThemePalette.DecorStar), 2.5f))
                        g.DrawPath(pg, path);
                }
            }

            int pad = big ? Math.Max((int)(18 * dsc), (int)(front.Width * 0.045)) : (int)(14 * dsc);
            Color ink = Enabled ? Ink : Mix(Ink, parentBg, 0.5);
            Color subInk = Enabled ? SubInk : Mix(SubInk, parentBg, 0.45);

            if (Index.Length > 0)
            {
                if (big)
                {
                    int nr = (int)(12 * dsc);
                    int nx = front.X + (int)(22 * dsc);
                    int ny = front.Y + front.Height / 2;
                    using (SolidBrush nb = new SolidBrush(Color.FromArgb(34, 24, 38)))
                        g.FillEllipse(nb, nx - nr, ny - nr, nr * 2, nr * 2);
                    using (Pen po = new Pen(Color.FromArgb(205, 240, 196, 112), 1.3f))
                        g.DrawEllipse(po, nx - nr, ny - nr, nr * 2, nr * 2);
                    using (Pen pi2 = new Pen(Color.FromArgb(85, 240, 196, 112), 1.0f))
                        g.DrawEllipse(pi2, nx - nr + 3, ny - nr + 3, (nr - 3) * 2, (nr - 3) * 2);
                    using (Font fi = new Font("Consolas", Math.Max(10f, 11f * dsc), FontStyle.Bold, GraphicsUnit.Pixel))
                    using (SolidBrush sb = new SolidBrush(Enabled ? IndexInk : ThemePalette.DisabledIndex))
                    using (StringFormat sf = new StringFormat())
                    {
                        sf.Alignment = StringAlignment.Center;
                        sf.LineAlignment = StringAlignment.Center;
                        g.DrawString(Index, fi, sb, new RectangleF(nx - nr, ny - nr, nr * 2, nr * 2), sf);
                    }
                }
                else
                {
                    float ifs = Math.Max(8.5f, 9f * dsc);
                    using (Font fi = new Font("Impact", ifs, FontStyle.Regular, GraphicsUnit.Pixel))
                    using (SolidBrush sb = new SolidBrush(Enabled ? IndexInk : ThemePalette.DisabledIndex))
                    {
                        SizeF sz = g.MeasureString(Index, fi);
                        g.DrawString(Index, fi, sb, front.Right - sz.Width - (int)(18 * dsc), front.Y + (int)(3 * dsc));
                    }
                }
            }

            int iconSize;
            int iconX, iconY;
            Color slotAccent = Color.Empty;
            if (big)
            {
                int sr = (int)(19 * dsc);
                int slotCx = front.X + (int)(58 * dsc);
                int slotCy = front.Y + front.Height / 2;
                slotAccent = GemColor(GemTag);
                DrawDiamondSlot(g, slotCx, slotCy, sr, slotAccent, Active || Hover, breathe);
                iconSize = (int)(sr * 0.98);
                iconX = slotCx - iconSize / 2;
                iconY = slotCy - iconSize / 2;
            }
            else
            {
                iconSize = (int)(18 * dsc);
                iconX = front.X + pad;
                iconY = front.Y + (front.Height - iconSize) / 2;
            }
            Color iconCol = big ? (Enabled ? slotAccent : Mix(slotAccent, parentBg, 0.5)) : ink;
            bool hasGlyphIcon = (IconFamily != null && IconGlyph != null && IconGlyph.Length > 0);
            if (hasGlyphIcon)
            {
                float ifs = iconSize * 1.12f;
                using (Font fig = new Font(IconFamily, ifs, FontStyle.Regular, GraphicsUnit.Pixel))
                using (SolidBrush sbg = new SolidBrush(iconCol))
                using (StringFormat sfmt = new StringFormat())
                {
                    sfmt.Alignment = StringAlignment.Center;
                    sfmt.LineAlignment = StringAlignment.Center;
                    g.DrawString(IconGlyph, fig, sbg,
                        new RectangleF(iconX - 2f * dsc, iconY - 2f * dsc, iconSize + 4f * dsc, iconSize + 4f * dsc), sfmt);
                }
            }
            else if (Icon != BtnIcon.None)
                DrawIcon(g, new Rectangle(iconX, iconY, iconSize, iconSize), iconCol, Icon);

            if (big)
            {
                Color tabAccent = GemColor(GemTag);
                DrawCategoryTab(g, front, TextSub, tabAccent, Active || Hover, dsc);
                float mfs = Math.Max(13f * dsc, Math.Min(19f * dsc, front.Height * 0.135f));
                Font fm = MakeTextFont(mfs, true);
                while (g.MeasureString(TextMain, fm).Width > front.Width - pad - (int)(96 * dsc) && mfs > 10f * dsc)
                {
                    fm.Dispose(); mfs -= 0.5f;
                    fm = MakeTextFont(mfs, true);
                }
                using (fm)
                using (SolidBrush sb = new SolidBrush(ink))
                {
                    float tx = front.X + (int)(90 * dsc);
                    float ty = front.Y + (front.Height - fm.Height) / 2f - (int)(2 * dsc);
                    g.DrawString(TextMain, fm, sb, tx, ty);
                }
                using (Pen pa = new Pen(Mix(ink, face, 0.35), 1.2f))
                {
                    int ax = front.Right - (int)(24 * dsc), ay = front.Bottom - (int)(20 * dsc);
                    g.DrawLine(pa, ax, ay, ax + (int)(8 * dsc), ay);
                    g.DrawLine(pa, ax + (int)(4 * dsc), ay - (int)(4 * dsc), ax + (int)(8 * dsc), ay);
                    g.DrawLine(pa, ax + (int)(4 * dsc), ay + (int)(4 * dsc), ax + (int)(8 * dsc), ay);
                }
                if (ThemePalette.IsNeon) DrawNeonDecor(g, front, dsc, GemTag, breathe);
            }
            else
            {
                float mfs = Math.Max(9f * dsc, Math.Min(11f * dsc, front.Height * 0.3f));
                int tx = iconX + ((hasGlyphIcon || Icon != BtnIcon.None) ? iconSize + (int)(9 * dsc) : 0);
                int textRightPad = ShowChevron ? (int)(34 * dsc) : (int)(16 * dsc);
                Font fm = MakeTextFont(mfs, true);
                while (g.MeasureString(TextMain, fm).Width > front.Right - tx - textRightPad && mfs > 7f * dsc)
                {
                    fm.Dispose(); mfs -= 0.5f;
                    fm = MakeTextFont(mfs, true);
                }
                using (fm)
                using (SolidBrush sb = new SolidBrush(ink))
                {
                    SizeF sz = g.MeasureString(TextMain, fm);
                    g.DrawString(TextMain, fm, sb, tx, front.Y + (front.Height - sz.Height) / 2f);
                }

                if (ShowChevron)
                {
                    int cx = front.Right - (int)(19 * dsc);
                    int cy = front.Y + front.Height / 2;
                    using (Pen pa = new Pen(subInk, 1.5f))
                    {
                        g.DrawLine(pa, cx - (int)(4 * dsc), cy - (int)(2 * dsc), cx, cy + (int)(2 * dsc));
                        g.DrawLine(pa, cx, cy + (int)(2 * dsc), cx + (int)(4 * dsc), cy - (int)(2 * dsc));
                    }
                }
            }
            // 状态点最后画：位置在右上角，图标/文字/装饰都不会盖住它
            if (!big) DrawStatusDot(g, front, dsc, Active, Enabled, breathe);
            path.Dispose();
            }
            catch (Exception exPaint)
            {
                try
                {
                    string log = System.IO.Path.Combine(
                        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                        "bevel_paint_error.txt");
                    System.IO.File.AppendAllText(log,
                        DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "\n" + exPaint + "\n\n");
                }
                catch { }
            }
        }
        public static void DrawIcon(Graphics g, Rectangle r, Color ink, BtnIcon kind)
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using (Pen p = new Pen(ink, 2f))
            {
                switch (kind)
                {
                    case BtnIcon.Folder:
                        g.DrawRectangle(p, r.X, r.Y + r.Height / 4, r.Width, r.Height * 3 / 4 - 1);
                        g.DrawLine(p, r.X + 2, r.Y + r.Height / 4, r.X + r.Width * 0.38f, r.Y + r.Height / 4);
                        g.DrawLine(p, r.X + r.Width * 0.38f, r.Y + r.Height / 4, r.X + r.Width * 0.46f, r.Y);
                        g.DrawLine(p, r.X + r.Width * 0.46f, r.Y, r.X + r.Width * 0.62f, r.Y);
                        g.DrawLine(p, r.X + r.Width * 0.62f, r.Y, r.X + r.Width * 0.68f, r.Y + r.Height / 4);
                        break;
                    case BtnIcon.Box:
                        g.DrawRectangle(p, r.X, r.Y, r.Width, r.Height);
                        g.DrawLine(p, r.X, r.Y + r.Height * 0.28f, r.X + r.Width, r.Y + r.Height * 0.28f);
                        g.DrawLine(p, r.X + r.Width * 0.5f, r.Y + r.Height * 0.28f, r.X + r.Width * 0.5f, r.Y + r.Height);
                        break;
                    case BtnIcon.Cube:
                        float cx = r.X + r.Width / 2f, cy = r.Y + r.Height / 2f;
                        PointF[] hex = new PointF[] {
                            new PointF(cx, r.Y - 2), new PointF(r.Right + 1, cy - r.Height / 4f),
                            new PointF(r.Right + 1, cy + r.Height / 4f), new PointF(cx, r.Bottom + 2),
                            new PointF(r.X - 1, cy + r.Height / 4f), new PointF(r.X - 1, cy - r.Height / 4f)
                        };
                        g.DrawPolygon(p, hex);
                        g.DrawLine(p, r.X - 1, cy - r.Height / 4f, cx, cy);
                        g.DrawLine(p, r.Right + 1, cy - r.Height / 4f, cx, cy);
                        g.DrawLine(p, cx, cy, cx, r.Bottom + 2);
                        break;
                    case BtnIcon.Play:
                        g.DrawRectangle(p, r.X, r.Y, r.Width, r.Height);
                        g.DrawLine(p, r.X + r.Width * 0.34f, r.Y + r.Height * 0.22f, r.X + r.Width * 0.78f, r.Y + r.Height / 2f);
                        g.DrawLine(p, r.X + r.Width * 0.78f, r.Y + r.Height / 2f, r.X + r.Width * 0.34f, r.Y + r.Height * 0.78f);
                        g.DrawLine(p, r.X + r.Width * 0.34f, r.Y + r.Height * 0.22f, r.X + r.Width * 0.34f, r.Y + r.Height * 0.78f);
                        break;
                    case BtnIcon.List:
                        for (int i = 0; i < 3; i++)
                            g.DrawLine(p, r.X, r.Y + r.Height * (0.18f + i * 0.32f), r.Right, r.Y + r.Height * (0.18f + i * 0.32f));
                        break;
                    case BtnIcon.Doc:
                        g.DrawRectangle(p, r.X + 3, r.Y, r.Width - 8, r.Height);
                        g.DrawLine(p, r.X + r.Width * 0.3f, r.Y + r.Height * 0.35f, r.X + r.Width * 0.72f, r.Y + r.Height * 0.35f);
                        g.DrawLine(p, r.X + r.Width * 0.3f, r.Y + r.Height * 0.62f, r.X + r.Width * 0.72f, r.Y + r.Height * 0.62f);
                        break;
                    case BtnIcon.Clean:
                        g.DrawRectangle(p, r.X + 3, r.Y, r.Width * 0.55f, r.Height);
                        g.DrawRectangle(p, r.X + r.Width * 0.55f, r.Y + r.Height * 0.35f, r.Width * 0.45f, r.Height * 0.65f);
                        break;
                    case BtnIcon.Stop:
                        g.DrawRectangle(p, r.X + r.Width / 4f, r.Y + r.Height / 4f, r.Width / 2f, r.Height / 2f);
                        break;
                }
            }
        }
    }

    // ---- 进度条：细轨 + 猩红填充 ----
    public class FlatProgress : Control
    {
        private int _max = 100, _val = 0;
        public bool Indeterminate = false;
        private Timer _t;
        private int _offset = 0;

        public int Maximum { get { return _max; } set { _max = value <= 0 ? 1 : value; Invalidate(); } }
        public int Value { get { return _val; } set { _val = value; Invalidate(); } }

        public FlatProgress()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            Height = 10;
            _t = new Timer(); _t.Interval = 60;
            _t.Tick += delegate { if (Indeterminate) { _offset = (_offset + 18) % Math.Max(1, Width); Invalidate(); } };
            _t.Start();
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.None;
            int h = Height;
            using (SolidBrush sb = new SolidBrush(ThemePalette.ProgTrack))
                g.FillRectangle(sb, 0, 0, Width, h);
            using (Pen p = new Pen(ThemePalette.ProgBorder, 1f))
                g.DrawRectangle(p, 0, 0, Width - 1, h - 1);

            if (Indeterminate)
            {
                int seg = Math.Max(60, Width / 5);
                int x = _offset - seg;
                using (SolidBrush sb = new SolidBrush(ThemePalette.ProgFill))
                    g.FillRectangle(sb, Math.Max(1, x), 1, seg, h - 2);
            }
            else
            {
                double r = (double)_val / _max;
                int fw = (int)((Width - 2) * r);
                using (SolidBrush sb = new SolidBrush(ThemePalette.ProgFill))
                    g.FillRectangle(sb, 1, 1, fw, h - 2);
                using (SolidBrush sb = new SolidBrush(ThemePalette.ProgHighlight))
                    g.FillRectangle(sb, 1, 1, fw, 1);
            }
        }
    }

    // 逐片晶体节点（路线 B）：单颗 PNG + 吊挂锚点/错相参数，各片独立摆动
    public class WingNode
    {
        public Image Img;
        public float Cx, Cy;      // 吊挂锚点（身体画布 0~1 比例）
        public float Lag;          // 相位滞后（秒）
        public float AmpDeg;       // 绕锚点摆幅（度）
        public float FloatPx;     // 纵向浮动（像素，按身体高度口径缩放）
        public float Dir;          // 旋转方向：左侧 +1 / 右侧 -1
        public float BoxH;         // 目标显示框高（856 基准画布像素）；<=0 回退直吃 PNG 像素旧口径
    }

    // ---- 芙兰朵露立绘位：运行时晶翼发亮 + 气泡 ----
    public class ChibiPanel : Control
    {
        public Image Art;
        public Image ArtBlink;        // 闭眼帧（与 Art 同尺寸，只有眼睛不同）
        public Image ArtAlt;          // 临时表情帧（脸红/汗滴/音符等，同一画布尺寸）
        public DateTime AltUntil = DateTime.MinValue;  // 表情保留截止时间
        public Image WingUL, WingUR, WingLL, WingLR;   // 四象限晶翼层（与 Art 同画布，画在身体后面）
        public Image WingUL_S, WingUR_S, WingLL_S, WingLR_S;  // 同一批晶体的侧后视版（已横向压窄），扇到背后时淡入
        public Image WingStem;                         // 枝条层：只在扇动档跟着甩
        private float _wingT = 0f;                     // 摆动相位（秒）
        private float _wingAmp = 1f;                   // 摆幅系数：点击/运行时可放大，平时 1
        public string Badge = "";     // 气泡文案（空字符串=不显示）
        public int BadgeKind = 0;     // 0=运行中 1=完成 2=异常
        public DateTime BadgeUntil = DateTime.MinValue;  // 气泡保留截止时间（仅非运行态用）
        private bool _running = false;
        private int _pulse = 0;
        private bool _blink = false;
        private float _bob = 0f;      // 呼吸/小跳上浮像素
        private float _squash = 0f;   // 呼吸收缩像素（只压顶部，脚不动）
        private float _zoom = 1f;     // 悬停/交互缩放，脚底为锚点

        public bool Running { get { return _running; } set { _running = value; Invalidate(); } }
        public int Pulse { get { return _pulse; } set { _pulse = value; Invalidate(); } }
        public float Bob { get { return _bob; } set { _bob = value; Invalidate(); } }
        public float Squash { get { return _squash; } set { _squash = value; Invalidate(); } }
        public float Zoom { get { return _zoom; } set { _zoom = value; Invalidate(); } }
        public bool Blink { get { return _blink; } set { if (_blink != value) { _blink = value; Invalidate(); } } }
        public float WingT { get { return _wingT; } set { _wingT = value; } }
        public float WingAmp { get { return _wingAmp; } set { _wingAmp = value; } }
        // 版本1 兼容：坐标归一化之前的老算法（固定 24 pad、硬编码翼锚点 214,200），
        // 只对四象限翼路径生效；为 false 时按 BaseW/BaseH 比例换算
        public bool LegacyCoords = false;

        // ---- 分层扇翼（See-through 分层 + 预渲染帧）：无翼身体 + 13 档翼帧 ----
        public Image Body;            // 无翼身体（与 Art 同尺寸）
        public Image BodyBlink;       // 无翼闭眼
        public Image BodyAlt;         // 无翼表情帧
        // ---- 表情层：整身帧数组 + 交叉淡化（非表情区像素两张完全一致，淡化只在眼嘴处显影）----
        public Image[] BodyFaces;     // 0=normal，其余为各表情整身帧（真分层贴片缺失时的回退路径）
        // ---- 真分层：单一身体底图（Body，帽/身唯一来源）+ 透明表情贴片 ----
        public Image[] FaceChips;     // 6 张透明脸贴片（与 BodyFaces 同序）；非空时优先于 BodyFaces
        public Image BlinkChip;       // 闭眼透明贴片（缺则眨眼回退 BodyBlink 整帧）
        public Image AltChip;         // 当前临时叠层透明贴片（脸红/汗滴/音符/惊讶；缺则回退 BodyAlt 整帧）
        // ---- 发型组件层：身体底之上叠加的透明头发/头饰件，支持整组切换与单件增删 ----
        public Image[] HairBack;      // 后脑/耳侧后发（脸轮廓之外，先画）
        public Image[] HairFront;     // 刘海/帽/蝴蝶结/小辫（脸与眼之后，后画）
        // ---- 眼睛鼠标追踪：虹膜跟随层（正常表情叠在贴片之上）----
        public Image EyeFollow;       // 虹膜/瞳孔可动层（与 Body 同画布）
        public float EyeCx = 424f / 856f;   // 双眼中心（源图归一化）
        public float EyeCy = 232f / 810f;
        // 眼珠目标偏移（源图像素，分轴；归一化视线向量乘出来的上限）
        public float EyeMaxX = 5f;
        public float EyeMaxY = 4f;
        public float EyeFollowLerp = 0.5f;   // 眼珠阻尼（越大越跟手）
        public float EyeDeadZone = 0.06f;    // 中心死区（归一化半径，圈内眼珠保持正中）
        public float EyeFactorX = 1f;         // 分轴系数
        public float EyeFactorY = 0.85f;
        // 头/身体小幅同向联动（平移=客户端像素，倾斜=角度），幅度更小、滞后更柔
        public float HeadLeanPx = 3f;
        public float HeadTiltDeg = 1.8f;
        public float HeadLerp = 0.12f;
        private float _eyeDX = 0f, _eyeDY = 0f;
        private float _headDX = 0f, _headDY = 0f, _headAng = 0f;
        public int FaceIdx = 0;       // 目标表情
        public int FaceFrom = 0;      // 淡化起点（上一张）
        public float FaceMix = 1f;    // 0→1 淡化进度，1=已完全切到 FaceIdx
        public Image[] WingFrames;    // 预渲染翼帧（0=原位 12=最大扇幅）
        public Image[] WingBreathFrames;  // 呼吸帧（0..16，最大 1.2°，待机缓慢起伏）
        public Image[] WingSweepFrames;   // 往背后收的透视帧（0=原位 12=翼展最窄）
        public Image[] WingSweepBigFrames; // 幅度更大的后收帧（高跳用）
        public bool WingUseBreath = false; // true=走呼吸帧，false=走扇动帧
        public bool WingUseSweep = false;  // true=走"往后收"帧（跳跃/待机后掠）
        public bool WingUseSweepBig = false; // true=走后收大档（高跳）
        public WingNode[] WingNodes;        // 逐片晶体节点（路线 B）；null/空=回退旧整帧/四象限
        public bool WingNodesOn = false;    // true=启用逐片节点层，替代整翼帧叠图
        private int _wingIdx = 0;
        public int WingFrameIdx
        {
            get { return _wingIdx; }
            set
            {
                if (WingFrames == null || WingFrames.Length == 0) { return; }
                int cap = WingFrames.Length;
                if (WingUseSweep && WingUseSweepBig && WingSweepBigFrames != null && WingSweepBigFrames.Length > 0)
                {
                    cap = WingSweepBigFrames.Length;
                }
                else if (WingUseSweep && WingSweepFrames != null && WingSweepFrames.Length > 0)
                {
                    cap = WingSweepFrames.Length;
                }
                else if (WingUseBreath && WingBreathFrames != null && WingBreathFrames.Length > 0)
                {
                    cap = WingBreathFrames.Length;
                }
                int i = value;
                if (i < 0) { i = 0; }
                if (i >= cap) { i = cap - 1; }
                if (i != _wingIdx) { _wingIdx = i; Invalidate(); }
            }
        }
        private bool Layered { get { return Body != null && WingFrames != null && WingFrames.Length > 0; } }

        // 单层晶翼：平时"呼吸式上下浮摆"，WingAmp 拉高时切换成"扇动"——往背后转：
        // 真后掠：back 越过 0.5 后，正面晶体淡出、侧后视版（已横向压窄的薄片）淡入，
        // 于是扇到最暗处看到的是「侧壁 + 棱线」而不是被压扁的正面
        // 翼层 padding 已改为 BaseW 比例计算（见 BlitWing 的 pad）

        private static float WingSmooth(float v, float a, float b)
        {
            if (b <= a) return v >= b ? 1f : 0f;
            float x = (v - a) / (b - a);
            if (x < 0f) x = 0f;
            if (x > 1f) x = 1f;
            return x * x * (3f - 2f * x);
        }

        // 坐标归一化：翼层图是 476x453（428+48，四周各留 24 的 padding），
        // 但锚点(px,py)始终按**身体图**尺寸表达，所以基准取 428x405。
        // 换分辨率时锚点/内边距按 iw/ih 等比走，不用重标。
        private const float BaseW = 428f, BaseH = 405f;
        private const float PadBase = 24f;

        private void BlitWing(Graphics g, Image img, Rectangle dr, int iw, int ih,
                              float px, float py, float ang, float cx, float scy,
                              float sc, float sh, float bob, float dim, float alpha)
        {
            if (img == null || alpha <= 0.004f) return;
            float sx = (float)dr.Width / iw;
            float sy = (float)dr.Height / ih;
            float pad = LegacyCoords ? PadBase : PadBase * iw / BaseW;
            bob = LegacyCoords ? bob : bob * ih / BaseH;
            GraphicsState st = g.Save();
            g.TranslateTransform(dr.X - pad * sx, dr.Y - pad * sy);
            g.ScaleTransform(sx, sy);
            g.TranslateTransform(px + pad, py + pad);
            g.RotateTransform(ang);
            g.ScaleTransform(cx * sc * sh, scy * sc * sh);
            g.TranslateTransform(-(px + pad), -(py + pad));
            g.TranslateTransform(0, bob);
            ColorMatrix cm = new ColorMatrix(new float[][] {
                new float[] { dim, 0, 0, 0, 0 },
                new float[] { 0, dim, 0, 0, 0 },
                new float[] { 0, 0, dim, 0, 0 },
                new float[] { 0, 0, 0, alpha, 0 },
                new float[] { 0, 0, 0, 0, 1 }
            });
            ImageAttributes ia = new ImageAttributes();
            ia.SetColorMatrix(cm);
            g.DrawImage(img, new Rectangle(0, 0, img.Width, img.Height),
                        0, 0, img.Width, img.Height, GraphicsUnit.Pixel, ia);
            ia.Dispose();
            g.Restore(st);
        }

        private void DrawWingLayer(Graphics g, Image img, Image side, Rectangle dr, int iw, int ih,
                                   float px, float py, float rotDeg, float grow, float phase, float t)
        {
            if (img == null && side == null) return;
            float amp = _wingAmp <= 0f ? 1f : _wingAmp;
            if (amp < 1f) amp = 1f;
            float ampEff = amp > 2.2f ? 2.2f : amp;
            bool flap = amp >= 1.5f;
            double period = flap ? 0.58 : 2.6;
            float ph = flap ? phase * 0.15f : phase;
            float osc = (float)Math.Sin(2 * Math.PI / period * t + ph);

            // 后转程度 0..1：扇动时整层往背后收，呼吸时只有极轻的一点
            float back = flap ? (0.5f + 0.5f * osc) * (ampEff / 2.2f) : 0.05f + 0.05f * osc;
            float cxBase = 1f - 0.16f * back;                     // 绕背后竖轴转：只压横向，纵向不动
            float sc = 1f + (flap ? 0.02f : grow) * ampEff * (0.35f + 0.65f * Math.Abs(osc));
            float rotMax = flap ? 0.2f : Math.Abs(rotDeg);
            float ang = (rotDeg < 0 ? -1f : 1f) * rotMax * ampEff * osc;
            float bob = flap ? -3f * back : 5.5f * ampEff * osc;  // 扇到背后时整体抬起（负=向上）
            float dim = 1f - 0.15f * back;                       // 转到背后变暗（景深）
            float sh = 1f - 0.04f * back;                        // 只留一点点后退感，主体靠横向压缩
            float scy = 1f - 0.02f * back;
            float t2 = side != null ? WingSmooth(back, 0.86f, 1.0f) : 0f;  // 侧后视淡入权重

            float cx = cxBase * (1f - 0.18f * t2);             // 过渡时正面再收一点，与侧视轮廓相接
            BlitWing(g, img, dr, iw, ih, px, py, ang, cx, scy, sc, sh, bob, dim, 1f - t2);
            if (t2 > 0.004f)
                BlitWing(g, side, dr, iw, ih, px, py, ang, 1f, scy, sc, sh, bob,
                         dim, t2);
        }

        // 枝条层：与晶翼**同一套后掠参数**——同相位收缩、同幅抬起、同档变暗，
        // 只是锚点留在枝根 (214,96) 不让枝离开头顶接线处；不做左右摇摆
        private void DrawStemLayer(Graphics g, Image img, Rectangle dr, int iw, int ih,
                                   float px, float py, float t)
        {
            if (img == null) return;

            float back, scaleX, scaleY, bob, dim;
            GetNodeWingRig(t, out back, out scaleX, out scaleY, out bob, out dim);
            BlitWing(g, img, dr, iw, ih, px, py, 0f,
                     scaleX, scaleY, 1f, 1f, bob, dim, 1f);
        }

        // 节点模式的点击/跳跃动作包络。PowerShell tick 已把动作进度写入 _wingIdx：
        // 惊吓/后掠均为 0..12；呼吸档的轻微浮动由整组共用，不再逐片改变相对位置。
        private float GetNodeActionAmount()
        {
            if (WingUseBreath && !WingUseSweep) return 0f;
            int idx = _wingIdx;
            if (idx < 0) idx = 0;
            return Math.Max(0f, Math.Min(1f, idx / 12f));
        }

        private float GetWingPad(int iw)
        {
            return LegacyCoords ? PadBase : PadBase * iw / BaseW;
        }

        // 枝条和晶珠必须消费同一个后掠系数；旧 _wingAmp 路径仅保留给非节点调用/测试。
        private float GetNodeWingBack(float t)
        {
            float amp = _wingAmp <= 0f ? 1f : _wingAmp;
            if (amp < 1f) amp = 1f;
            float ampEff = amp > 2.2f ? 2.2f : amp;
            float legacyBack = 0f;
            if (amp >= 1.5f)
            {
                float osc = (float)Math.Sin(2 * Math.PI / 0.58 * t);
                float b = ampEff / 2.2f;
                legacyBack = (0.5f + 0.5f * osc) * b;
            }

            float action = GetNodeActionAmount();
            float nodeBack = 0f;
            if (WingUseSweep && action > 0.001f)
            {
                nodeBack = action * (WingUseSweepBig ? 0.72f : 0.55f);
            }
            else if (!WingUseSweep && !WingUseBreath && action > 0.001f)
            {
                nodeBack = 0.22f * action;
            }
            return Math.Max(legacyBack, nodeBack);
        }

        // 待机呼吸波：0=呼气收翼，1=吸气展翼。点击/跳跃/定时后掠动作期间让位给动作包络。
        private float GetNodeWingIdleBreath(float t)
        {
            if (WingUseSweep || !WingUseBreath) return 0f;
            if (GetNodeActionAmount() > 0.001f) return 0f;
            return 0.5f - 0.5f * (float)Math.Cos(2.0 * Math.PI / 2.6 * t);
        }

        // 枝条与晶珠共用的最终翼组矩阵：动作后掠 + 待机呼吸都在这里合成，避免两层参数漂移。
        private void GetNodeWingRig(float t, out float back, out float scaleX, out float scaleY,
                                    out float bob, out float dim)
        {
            back = GetNodeWingBack(t);
            float breath = GetNodeWingIdleBreath(t);
            float openSigned = (breath - 0.5f) * 2f;

            // 待机只给约 0.8% 横向展收、0.3% 纵向起伏和 1 源像素抬升，避免变成明显扇翅膀。
            float idleScaleX = 1f + 0.008f * openSigned;
            float idleScaleY = 1f + 0.003f * openSigned;
            float idleLift = -1.0f * breath;

            scaleX = (1f - 0.32f * back) * (1f - 0.04f * back) * idleScaleX;
            scaleY = (1f - 0.04f * back) * idleScaleY;
            bob = -3f * back + idleLift;
            dim = 1f - 0.12f * back;
        }

        // 路线 B：所有晶珠与 padded 枝条图使用完全相同的源坐标变换。
        // 节点 JSON 的 center/box 是 856 身体坐标；枝条图四周有 pad，因此统一换算到 padded 源图坐标。
        private void DrawWingNodes(Graphics g, Rectangle dr, int iw, int ih, float t, float px, float py)
        {
            if (WingNodes == null || WingNodes.Length == 0) return;

            float back, scaleX, scaleY, bob, dim;
            GetNodeWingRig(t, out back, out scaleX, out scaleY, out bob, out dim);
            float pad = GetWingPad(iw);
            float sx = dr.Width / (float)iw;
            float sy = dr.Height / (float)ih;

            // 与 DrawStemLayer/BlitWing 使用同一组 scale/bob/pivot，保证枝端晶珠不发生相对滑移。
            float pivotX = px + pad;
            float pivotY = py + pad;

            GraphicsState st = g.Save();
            g.TranslateTransform(dr.X - pad * sx, dr.Y - pad * sy);
            g.ScaleTransform(sx, sy);
            g.TranslateTransform(pivotX, pivotY);
            g.ScaleTransform(scaleX, scaleY);
            g.TranslateTransform(-pivotX, -pivotY);
            g.TranslateTransform(0, bob);
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;

            foreach (WingNode n in WingNodes)
            {
                if (n == null || n.Img == null) continue;

                float targetH = n.BoxH > 0f ? n.BoxH : n.Img.Height;
                float targetW = n.Img.Width * (targetH / n.Img.Height);
                float cx = n.Cx * iw + pad;
                float cy = n.Cy * ih + pad;

                if (targetW < 1f) targetW = 1f;
                if (targetH < 1f) targetH = 1f;
                g.DrawImage(n.Img, cx - targetW / 2f, cy - targetH / 2f, targetW, targetH);
            }
            g.Restore(st);
        }

        // 身体层绘制。
        // 真分层（FaceChips 非空）：Body 是帽子/身体唯一来源只画一次，表情/眨眼/临时叠层
        // 全部走透明贴片叠画——于是帽子只存在于底图一张图上，改帽子不再需要同步整身帧。
        // 旧路径（贴片缺失时回退）：画表情整身帧，FaceMix<1 时把上一张按 alpha 叠在上面做交叉淡化。
        // 两张表情帧除眼嘴外像素完全一致，所以淡化只在五官处显影，不会出现重影或色带。
        // 眼睛鼠标追踪：虹膜层朝光标方向小幅偏移（仅正常表情，眨眼/临时表情/其他表情不跟）
        // 每帧根据光标位置更新「眼珠偏移 + 头身联动」目标，各自阻尼到当前值。
        // 归一化：以脸中心为原点、按宠物半宽/半高压到 -1..1；中心死区内保持正中。
        private void UpdateGaze(PointF[] dp, int iw, int ih, float dw2f, float dh2f)
        {
            bool tempAlt = (ArtAlt != null && DateTime.Now <= AltUntil);
            bool blinkOn = (_blink && BodyBlink != null);
            bool idle = tempAlt || blinkOn || FaceIdx != 0;

            float gx = 0f, gy = 0f;
            if (!idle)
            {
                float hx = dp[0].X + EyeCx * dw2f;
                float hy = dp[0].Y + EyeCy * dh2f;
                Point cur = PointToClient(Cursor.Position);
                float nx = (cur.X - hx) / (dw2f * 0.5f);
                float ny = (cur.Y - hy) / (dh2f * 0.5f);
                float mag = (float)Math.Sqrt(nx * nx + ny * ny);
                if (mag < EyeDeadZone) { nx = 0f; ny = 0f; mag = 0f; }
                if (mag > 1f) { nx /= mag; ny /= mag; mag = 1f; }
                // 边缘软阻力：靠近边缘再压一点，避免眼珠顶到眼白边缘
                if (mag > 0.8f)
                {
                    float k = 1f - 0.25f * (mag - 0.8f) / 0.2f;
                    nx *= k; ny *= k;
                }
                gx = nx * EyeFactorX;
                gy = ny * EyeFactorY;
            }

            // 眼珠目标（源图像素）
            float tx = gx * EyeMaxX;
            float ty = gy * EyeMaxY;
            _eyeDX += (tx - _eyeDX) * EyeFollowLerp;
            _eyeDY += (ty - _eyeDY) * EyeFollowLerp;

            // 头身目标：平移 + 绕脚底微旋，幅度更小、滞后更柔
            float htx = gx * HeadLeanPx;
            float hty = gy * HeadLeanPx * 0.5f;
            float hang = gx * HeadTiltDeg;
            _headDX += (htx - _headDX) * HeadLerp;
            _headDY += (hty - _headDY) * HeadLerp;
            _headAng += (hang - _headAng) * HeadLerp;
        }

        // 头身联动变换：绕脚底锚点微旋 + 小幅平移，身体/贴片/眼珠/晶翼整体跟随
        private void ApplyHeadTransform(Graphics g, PointF[] dp, float dw2f, float dh2f)
        {
            float ax = dp[0].X + dw2f * 0.5f;
            float ay = dp[0].Y + dh2f;   // 脚底锚点
            g.TranslateTransform(ax + _headDX, ay + _headDY);
            g.RotateTransform(_headAng);
            g.TranslateTransform(-ax, -ay);
        }

        // 眼眶遮罩椭圆（源图坐标：中心 x/y、半宽/半高）；可见眼白范围，压住虹膜外延不越出眼线
        private static readonly float[,] EyeSockets = new float[,]
        {
            { 380f, 232f, 24f, 17f },
            { 469f, 229f, 20f, 17f }
        };

        private void DrawEyeFollow(Graphics g, PointF[] dp, int iw, int ih, float dw2f, float dh2f)
        {
            if (EyeFollow == null) return;
            bool tempAlt = (ArtAlt != null && DateTime.Now <= AltUntil);
            bool blinkOn = (_blink && BodyBlink != null);
            if (tempAlt || blinkOn || FaceIdx != 0) return;

            float scx = (dp[1].X - dp[0].X) / iw;
            float scy = (dp[2].Y - dp[0].Y) / ih;
            if (scx <= 0f || scy <= 0f) return;

            // 眼眶遮罩：虹膜/瞳孔滑到哪都被裁在眼眶内，外延暖色边不会压到眼线/眼白
            GraphicsPath eyeClip = new GraphicsPath();
            for (int k = 0; k < EyeSockets.GetLength(0); k++)
            {
                float ex = EyeSockets[k, 0], ey = EyeSockets[k, 1];
                float erx = EyeSockets[k, 2], ery = EyeSockets[k, 3];
                float cx = dp[0].X + ex * scx;
                float cy = dp[0].Y + ey * scy;
                eyeClip.AddEllipse(cx - erx * scx, cy - ery * scy, erx * 2f * scx, ery * 2f * scy);
            }

            GraphicsState st = g.Save();
            g.SetClip(eyeClip, CombineMode.Replace);
            g.TranslateTransform(dp[0].X + _eyeDX * scx, dp[0].Y + _eyeDY * scy);
            g.ScaleTransform(scx, scy);
            g.DrawImage(EyeFollow, 0, 0, iw, ih);
            g.Restore(st);
            eyeClip.Dispose();
        }

        // 发型组件层：按数组顺序把透明头发/头饰件叠到当前平行四边形上（与 Body 同画布尺寸）
        private void DrawHairLayer(Graphics g, PointF[] dp, Image[] arr)
        {
            if (arr == null) return;
            foreach (var img in arr) { if (img != null) { g.DrawImage(img, dp); } }
        }

        private void DrawBodyFaces(Graphics g, PointF[] dp, Image fallback, int iw, int ih)
        {
            // 临时表情（脸红/汗滴/音符/惊讶）和眨眼帧优先级高于表情层
            bool tempAlt = (ArtAlt != null && DateTime.Now <= AltUntil);
            bool blinkOn = (_blink && BodyBlink != null);

            // ---- 真分层路径：底图 + 透明表情贴片 ----
            if (Body != null && FaceChips != null && FaceChips.Length > 0)
            {
                if (tempAlt && AltChip != null)
                {
                    g.DrawImage(Body, dp);
                    g.DrawImage(AltChip, dp);
                    return;
                }
                if (blinkOn && BlinkChip != null)
                {
                    g.DrawImage(Body, dp);
                    g.DrawImage(BlinkChip, dp);
                    return;
                }
                if (!tempAlt && !blinkOn)
                {
                    Image ca = (FaceFrom >= 0 && FaceFrom < FaceChips.Length) ? FaceChips[FaceFrom] : null;
                    Image cb = (FaceIdx >= 0 && FaceIdx < FaceChips.Length) ? FaceChips[FaceIdx] : null;
                    float mix = FaceMix;
                    g.DrawImage(Body, dp);
                    if (mix >= 0.998f || ca == cb || ca == null)
                    {
                        // 淡化已走完（或起点缺）：只画目标贴片，避免同图叠两遍加深羽化边
                        Image c = (cb != null) ? cb : ca;
                        if (c != null) { g.DrawImage(c, dp); }
                        return;
                    }
                    if (ca != null) { g.DrawImage(ca, dp); }
                    if (mix > 0.002f && cb != null) { DrawImageAlpha(g, dp, cb, mix, iw, ih); }
                    return;
                }
                // 临时叠层/眨眼在位但对应贴片缺失 → 落到下面旧整身帧路径
            }

            // ---- 旧路径：整身帧交叉淡化（贴片缺失时的回退）----
            Image fa = fallback, fb = null;
            if (BodyFaces != null && BodyFaces.Length > 0 && !tempAlt && !blinkOn)
            {
                if (FaceFrom >= 0 && FaceFrom < BodyFaces.Length && BodyFaces[FaceFrom] != null) { fa = BodyFaces[FaceFrom]; }
                if (FaceIdx >= 0 && FaceIdx < BodyFaces.Length) { fb = BodyFaces[FaceIdx]; }
            }
            if (fa == null) { return; }
            g.DrawImage(fa, dp);

            float mix2 = FaceMix;
            if (fb == null || fb == fa || mix2 <= 0.002f || mix2 >= 0.998f) { return; }
            DrawImageAlpha(g, dp, fb, mix2, iw, ih);
        }

        // 与 dp 完全相同的仿射（三点都是轴对齐，等价于平移+缩放），按给定 alpha 叠画一张图，
        // 保证过渡图与底图不抖
        private void DrawImageAlpha(Graphics g, PointF[] dp, Image img, float alpha, int iw, int ih)
        {
            float sx = (dp[1].X - dp[0].X) / iw;
            float sy = (dp[2].Y - dp[0].Y) / ih;
            if (sx <= 0f || sy <= 0f) { return; }
            GraphicsState st = g.Save();
            g.TranslateTransform(dp[0].X, dp[0].Y);
            g.ScaleTransform(sx, sy);
            ColorMatrix cm = new ColorMatrix(new float[][] {
                new float[] { 1, 0, 0, 0, 0 },
                new float[] { 0, 1, 0, 0, 0 },
                new float[] { 0, 0, 1, 0, 0 },
                new float[] { 0, 0, 0, alpha, 0 },
                new float[] { 0, 0, 0, 0, 1 }
            });
            ImageAttributes ia = new ImageAttributes();
            ia.SetColorMatrix(cm);
            g.DrawImage(img, new Rectangle(0, 0, iw, ih), 0, 0, iw, ih, GraphicsUnit.Pixel, ia);
            ia.Dispose();
            g.Restore(st);
        }

        public ChibiPanel()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw |
                     ControlStyles.SupportsTransparentBackColor, true);
            BackColor = Color.Transparent;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Image use = Art;
            Image bodyUse = Body;
            if (ArtAlt != null && DateTime.Now <= AltUntil) { use = ArtAlt; bodyUse = BodyAlt; }
            else if (_blink && ArtBlink != null) { use = ArtBlink; bodyUse = BodyBlink; }
            if (Layered && bodyUse != null) { use = bodyUse; }
            if (use == null) return;
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;

            int iw = use.Width, ih = use.Height;
            float s = Math.Min((float)(Width - 16) / iw, (float)(Height - 16) / ih);
            int dw = (int)(iw * s), dh = (int)(ih * s);
            int dx = (Width - dw) / 2, dy = Height - dh;

            // 呼吸/小跳/悬停缩放：脚底钉在原位，只动上半身
            // 注意：身体与翼必须用同一套"浮点"目标矩形（dp）绘制。
            // 早期版本把位移取整成整数像素，2.6 秒里身体只有 0/1/2 三档，翼却有 17 档，
            // 视觉上就是"翼在平滑呼吸、身体一顿一顿"，看起来不同步。
            float z = _zoom <= 0f ? 1f : _zoom;
            float dw2f = dw * z;
            float dh2f = dh * z;
            float dx2f = dx + (dw - dw2f) / 2f;
            float sqf = _squash;
            float dyTop = Height - dh2f + sqf + _bob;   // 底边 = Height + _bob，脚不下沉
            int dw2 = (int)Math.Round(dw2f);
            int dh2 = (int)Math.Round(dh2f);
            int dx2 = (int)Math.Round(dx2f);
            int sq = (int)Math.Round(sqf);
            int bob = (int)Math.Round(_bob);
            Rectangle dr = new Rectangle(dx2, Height - dh2 + sq + bob, dw2, Math.Max(4, dh2 - sq));
            // 三点平行四边形：左上 / 右上 / 左下，允许 .5px 级别的亚像素位移
            PointF[] dp = new PointF[3];
            dp[0] = new PointF(dx2f, dyTop);
            dp[1] = new PointF(dx2f + dw2f, dyTop);
            dp[2] = new PointF(dx2f, dyTop + Math.Max(4f, dh2f - sqf));

            // 晶翼统一画在身体之前：身体盖住翼根，扇动时越界到人物区域的翼片也不会浮到人物前面。
            // 节点模式下枝条与晶体共用动作包络；四象限/整翼帧路径共用同一锚点与相位。
            if (Layered && bodyUse != null)
            {
                // 分层路径：无翼身体只做呼吸/缩放，翼按帧索引整张叠上去（翼已含枝，随帧一起转）
                UpdateGaze(dp, iw, ih, dw2f, dh2f);
                GraphicsState headSt = g.Save();
                ApplyHeadTransform(g, dp, dw2f, dh2f);

                // 翅膀必须先于身体绘制：扇动压到人物区域时由无翼身体盖住，避免翼片浮到人物前面。
                bool nodesOn = WingNodesOn && WingNodes != null && WingNodes.Length > 0;
                if (nodesOn)
                {
                    // 路线 B：枝条和晶体都在身体下层，并使用同一组肩根锚点/动作矩阵。
                    float sax = LegacyCoords ? 214f : 0.5f * iw;
                    float say = LegacyCoords ? 200f : 0.4938f * ih;
                    if (WingStem != null)
                    {
                        DrawStemLayer(g, WingStem, dr, iw, ih, sax, say, _wingT);
                    }
                    DrawWingNodes(g, dr, iw, ih, _wingT, sax, say);
                }
                else
                {
                    // 待机走呼吸帧（17 档 0→1.2°），扇动走主帧（13 档 0→8°）
                    Image[] fc = WingFrames;
                    if (WingUseSweep && WingUseSweepBig && WingSweepBigFrames != null && WingSweepBigFrames.Length > 0) { fc = WingSweepBigFrames; }
                    else if (WingUseSweep && WingSweepFrames != null && WingSweepFrames.Length > 0) { fc = WingSweepFrames; }
                    else if (WingUseBreath && WingBreathFrames != null && WingBreathFrames.Length > 0) { fc = WingBreathFrames; }
                    int fi = _wingIdx;
                    if (fi < 0) { fi = 0; }
                    if (fi >= fc.Length) { fi = fc.Length - 1; }
                    Image wf = fc[fi];
                    if (wf != null) { g.DrawImage(wf, dp); }
                }

                DrawBodyFaces(g, dp, bodyUse, iw, ih);
                DrawEyeFollow(g, dp, iw, ih, dw2f, dh2f);
                DrawHairLayer(g, dp, HairBack);
                DrawHairLayer(g, dp, HairFront);
                g.Restore(headSt);
            }
            else
            {
                float aw = LegacyCoords ? 214f : 0.5f * iw;
                float ah = LegacyCoords ? 200f : 0.4938f * ih;
                DrawWingLayer(g, WingUL, WingUL_S, dr, iw, ih, aw, ah, 0f, 0.060f, 0f, _wingT);
                DrawWingLayer(g, WingUR, WingUR_S, dr, iw, ih, aw, ah, 0f, 0.060f, 0f, _wingT);
                DrawWingLayer(g, WingLL, WingLL_S, dr, iw, ih, aw, ah, 0f, 0.048f, 0f, _wingT);
                DrawWingLayer(g, WingLR, WingLR_S, dr, iw, ih, aw, ah, 0f, 0.048f, 0f, _wingT);
            }

            // 运行态：晶翼外发光（两层错位放大 + 提亮，纯 GDI+ 近似泛光）
            if (_running && _pulse > 0)
            {
                float phase = (float)Math.Abs(Math.Sin(_pulse / 20.0 * Math.PI));
                for (int k = 2; k >= 1; k--)
                {
                    int pad = k * 4 + 2;
                    Rectangle gl = new Rectangle(dr.X - pad, dr.Y - pad,
                                                 dr.Width + pad * 2, dr.Height + pad);
                    float a = (0.34f / k) * (0.35f + 0.65f * phase);
                    ColorMatrix cm = new ColorMatrix(new float[][] {
                        new float[] { 1, 0, 0, 0, 0 },
                        new float[] { 0, 1, 0, 0, 0 },
                        new float[] { 0, 0, 1, 0, 0 },
                        new float[] { 0, 0, 0, a, 0 },
                        new float[] { 0.34f, 0.20f, 0.12f, 0, 1 }
                    });
                    ImageAttributes ia = new ImageAttributes();
                    ia.SetColorMatrix(cm);
                    g.DrawImage(use, gl, 0, 0, iw, ih, GraphicsUnit.Pixel, ia);
                    ia.Dispose();
                }
            }

            if (!Layered) { g.DrawImage(use, dp); }

            // 气泡：运行中始终显示；结束后按 BadgeUntil 保留一段时间
            string msg = Badge;
            bool show = false;
            bool poke = (msg != null && msg.Length > 0 && BadgeKind == 4 && DateTime.Now <= BadgeUntil);
            if (_running)
            {
                // 运行中默认显示"运行中"，但点击闲聊（Kind=4）可以临时抢占气泡
                if (!poke && (msg == null || msg.Length == 0)) { msg = "运行中"; }
                show = true;
            }
            else if (msg != null && msg.Length > 0 && DateTime.Now <= BadgeUntil)
            {
                show = true;
            }
            if (!show) return;

            Color accent = ThemePalette.BadgeAccent;
            if (BadgeKind == 1) { accent = Color.FromArgb(80, 220, 170); }
            else if (BadgeKind == 2) { accent = Color.FromArgb(240, 120, 110); }
            else if (BadgeKind == 3) { accent = Color.FromArgb(159, 153, 183); }
            else if (BadgeKind == 4) { accent = Color.FromArgb(199, 178, 255); }

            Font f = new Font("思源黑体", 10.5f, FontStyle.Bold);
            SizeF sz = g.MeasureString(msg, f);
            int bw = (int)sz.Width + 34, bh = (int)sz.Height + 14;
            int bx = dr.X + 2, by = dr.Y + 2;
            if (bx + bw > Width - 2) { bx = Width - bw - 2; }
            if (bx < 2) { bx = 2; }
            if (by < 2) { by = 2; }
            Rectangle br = new Rectangle(bx, by, bw, bh);
            float edgeWidth = poke ? 1f : 1.4f;
            int tailAlpha = poke ? 90 : 180;
            Color edgeColor = poke ? Color.FromArgb(150, 18, 10, 28) : Color.FromArgb(220, accent);
            using (SolidBrush sb = new SolidBrush(ThemePalette.BadgeBg)) g.FillRectangle(sb, br);
            using (Pen p = new Pen(edgeColor, edgeWidth)) g.DrawRectangle(p, br);
            using (SolidBrush sb = new SolidBrush(ThemePalette.BadgeText))
                g.DrawString(msg, f, sb, bx + 18, by + 5);
            using (SolidBrush sb = new SolidBrush(Color.FromArgb(200, accent)))
                g.FillEllipse(sb, bx + 7, by + bh / 2 - 4, 8, 8);
            using (Pen p = new Pen(Color.FromArgb(tailAlpha, accent), 1f))
                g.DrawLine(p, bx + 14, br.Bottom, bx + 14, br.Bottom + 8);
            f.Dispose();
        }
    }

    // 深色弹出菜单（人物版本选择用）
    public class DarkColorTable : ProfessionalColorTable
    {
        public override Color MenuItemSelected { get { return ThemePalette.MenuSel; } }
        public override Color MenuItemSelectedGradientBegin { get { return ThemePalette.MenuSel; } }
        public override Color MenuItemSelectedGradientEnd { get { return ThemePalette.MenuSel; } }
        public override Color MenuItemBorder { get { return Color.Empty; } }
        public override Color MenuBorder { get { return ThemePalette.MenuBorder; } }
        public override Color ToolStripDropDownBackground { get { return ThemePalette.MenuBg; } }
        public override Color ToolStripBorder { get { return ThemePalette.MenuBorder; } }
        public override Color ImageMarginGradientBegin { get { return ThemePalette.MenuBg; } }
        public override Color ImageMarginGradientMiddle { get { return ThemePalette.MenuBg; } }
        public override Color ImageMarginGradientEnd { get { return ThemePalette.MenuBg; } }
        public override Color SeparatorDark { get { return ThemePalette.MenuSep; } }
        public override Color SeparatorLight { get { return ThemePalette.MenuSep; } }
    }

    public class DarkMenuRenderer : ToolStripProfessionalRenderer
    {
        public DarkMenuRenderer() : base(new DarkColorTable()) { }

        protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e)
        {
            e.TextColor = e.Item.Selected ? ThemePalette.MenuSelText : ThemePalette.MenuText;
            base.OnRenderItemText(e);
        }

        // 悬停/选中：深褐底 + 左侧金条，跟主界面“选中一行”的语言一致
        protected override void OnRenderMenuItemBackground(ToolStripItemRenderEventArgs e)
        {
            if (!e.Item.Selected) { return; }
            Rectangle r = new Rectangle(3, 2, e.Item.Width - 6, e.Item.Height - 4);
            using (SolidBrush b = new SolidBrush(ThemePalette.MenuSelBg))
                e.Graphics.FillRectangle(b, r);
            using (SolidBrush g = new SolidBrush(ThemePalette.MenuBar))
                e.Graphics.FillRectangle(g, 3, 2, 2, e.Item.Height - 4);
        }

        protected override void OnRenderSeparator(ToolStripSeparatorRenderEventArgs e)
        {
            using (Pen p = new Pen(ThemePalette.MenuSep))
                e.Graphics.DrawLine(p, 14, e.Item.Height / 2, e.Item.Width - 14, e.Item.Height / 2);
        }

        protected override void OnRenderToolStripBackground(ToolStripRenderEventArgs e)
        {
            using (SolidBrush b = new SolidBrush(ThemePalette.MenuBg))
                e.Graphics.FillRectangle(b, e.AffectedBounds);
        }

        protected override void OnRenderToolStripBorder(ToolStripRenderEventArgs e)
        {
            if (e.ToolStrip is ToolStripDropDown)
            {
                using (Pen p = new Pen(ThemePalette.MenuBorder))
                    e.Graphics.DrawRectangle(p, 0, 0, e.ToolStrip.Width - 1, e.ToolStrip.Height - 1);
            }
        }
    }

    // 自绘日志列表：水印按视口固定绘制，每一行文字直接画在水印上层；
    // 用 ListBox 的滚动/多选能力避开原生 RichTextBox 透明背景重绘残影。
    public class LogListBox : ListBox
    {
        private Image _watermarkImage;
        private bool _watermarkVisible;
        private float _watermarkOpacity = 0.26f;
        private Rectangle _watermarkBounds = Rectangle.Empty;
        private int _textLength;
        private int _selectionStart;
        private int _maxTextWidth;

        public LogListBox()
        {
            DrawMode = DrawMode.OwnerDrawFixed;
            SelectionMode = SelectionMode.None;
            BorderStyle = BorderStyle.None;
            HorizontalScrollbar = true;
            DoubleBuffered = true;
            BackColor = Color.FromArgb(24, 20, 30);
            ForeColor = Color.FromArgb(232, 230, 242);
            ItemHeight = Font.Height + 5;
        }

        public Image WatermarkImage
        {
            get { return _watermarkImage; }
            set { _watermarkImage = value; Invalidate(); }
        }

        public bool WatermarkVisible
        {
            get { return _watermarkVisible; }
            set
            {
                if (_watermarkVisible != value)
                {
                    _watermarkVisible = value;
                    Invalidate();
                }
            }
        }

        public float WatermarkOpacity
        {
            get { return _watermarkOpacity; }
            set { _watermarkOpacity = Math.Max(0f, Math.Min(1f, value)); Invalidate(); }
        }

        public Rectangle WatermarkBounds
        {
            get { return _watermarkBounds; }
            set
            {
                if (_watermarkBounds != value)
                {
                    _watermarkBounds = value;
                    Invalidate();
                }
            }
        }

        // 兼容旧 RichTextBox 调用；自绘列表不自动换行，由横向滚动承接长行。
        public bool WordWrap { get; set; }
        public bool ReadOnly { get; set; }

        public int SelectionStart
        {
            get { return _selectionStart; }
            set { _selectionStart = value; }
        }

        public int TextLength
        {
            get { return _textLength; }
        }

        public string[] Lines
        {
            get
            {
                string[] lines = new string[Items.Count];
                for (int i = 0; i < Items.Count; i++)
                    lines[i] = Convert.ToString(Items[i]);
                return lines;
            }
        }

        public void AppendText(string text)
        {
            if (text == null) return;

            string normalized = text.Replace("\r\n", "\n").Replace('\r', '\n');
            if (normalized.EndsWith("\n"))
                normalized = normalized.Substring(0, normalized.Length - 1);

            string[] parts = normalized.Split('\n');
            BeginUpdate();
            try
            {
                using (Graphics g = CreateGraphics())
                {
                    foreach (string line in parts)
                    {
                        Items.Add(line);
                        Size sz = TextRenderer.MeasureText(g, line, Font,
                            new Size(int.MaxValue, int.MaxValue),
                            TextFormatFlags.NoPrefix | TextFormatFlags.NoClipping);
                        if (sz.Width > _maxTextWidth) _maxTextWidth = sz.Width;
                    }
                }
                HorizontalExtent = _maxTextWidth + 28;
                _textLength += text.Length;
            }
            finally
            {
                EndUpdate();
            }

            ScrollToCaret();
            OnTextChanged(EventArgs.Empty);
        }

        public void Clear()
        {
            BeginUpdate();
            Items.Clear();
            EndUpdate();
            _textLength = 0;
            _selectionStart = 0;
            _maxTextWidth = 0;
            HorizontalExtent = 0;
            OnTextChanged(EventArgs.Empty);
        }

        public void ScrollToCaret()
        {
            if (Items.Count > 0)
                TopIndex = Items.Count - 1;
        }

        protected override void OnFontChanged(EventArgs e)
        {
            base.OnFontChanged(e);
            ItemHeight = Font.Height + 5;
            RecalculateHorizontalExtent();
        }

        private void RecalculateHorizontalExtent()
        {
            _maxTextWidth = 0;
            using (Graphics g = CreateGraphics())
            {
                foreach (object item in Items)
                {
                    string line = Convert.ToString(item);
                    Size sz = TextRenderer.MeasureText(g, line, Font,
                        new Size(int.MaxValue, int.MaxValue),
                        TextFormatFlags.NoPrefix | TextFormatFlags.NoClipping);
                    if (sz.Width > _maxTextWidth) _maxTextWidth = sz.Width;
                }
            }
            HorizontalExtent = _maxTextWidth + 28;
        }

        private void DrawWatermark(Graphics g, Rectangle clip)
        {
            if (!_watermarkVisible || _watermarkImage == null ||
                _watermarkBounds.Width <= 2 || _watermarkBounds.Height <= 2)
                return;

            GraphicsState state = g.Save();
            try
            {
                g.SetClip(clip, CombineMode.Intersect);
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                using (ImageAttributes attrs = new ImageAttributes())
                {
                    ColorMatrix cm = new ColorMatrix();
                    cm.Matrix33 = _watermarkOpacity;
                    cm.Matrix44 = 1.0f;
                    attrs.SetColorMatrix(cm, ColorMatrixFlag.Default, ColorAdjustType.Bitmap);
                    g.DrawImage(_watermarkImage, _watermarkBounds,
                        0, 0, _watermarkImage.Width, _watermarkImage.Height,
                        GraphicsUnit.Pixel, attrs);
                }
            }
            finally
            {
                g.Restore(state);
            }
        }

        protected override void OnDrawItem(DrawItemEventArgs e)
        {
            if (e.Index < 0) return;

            Graphics g = e.Graphics;
            Rectangle b = e.Bounds;

            using (SolidBrush bg = new SolidBrush(BackColor))
                g.FillRectangle(bg, b);

            DrawWatermark(g, b);

            string text = Convert.ToString(Items[e.Index]);
            Rectangle textRect = new Rectangle(b.X + 7, b.Y + 2, Math.Max(2048, b.Width + 4096), b.Height - 2);
            TextRenderer.DrawText(g, text, Font, textRect, ForeColor,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter |
                TextFormatFlags.NoPrefix | TextFormatFlags.NoClipping);
        }

        protected override void WndProc(ref Message m)
        {
            const int WM_ERASEBKGND = 0x0014;
            if (m.Msg == WM_ERASEBKGND)
            {
                using (Graphics g = Graphics.FromHdc(m.WParam))
                {
                    g.Clear(BackColor);
                    DrawWatermark(g, ClientRectangle);
                }
                m.Result = (IntPtr)1;
                return;
            }
            base.WndProc(ref m);
        }
    }

    // ---- 主题列表（替掉系统 ListBox / CheckedListBox）----
    // 系统 ListBox 在 Win10/11 下：选中项是系统蓝、滚动条是浅灰白、边框是灰蓝，
    // 跟暗底界面完全不搭；CheckedListBox 的复选框也是系统蓝方块。
    // 这里自绘一版：暗色行、主题色选中、主题色复选框、细描边，API 与原生一致
    // （Items / SelectedIndex / SelectedIndexChanged / ItemCheck / SetItemChecked）。
    // 配色一律在绘制时现读 ThemePalette，不写死在类里：换皮肤时跟着主题走。
    public class ThemedListBox : ListBox
    {
        public ThemedListBox()
        {
            DrawMode = DrawMode.OwnerDrawFixed;
            BorderStyle = BorderStyle.None;
            DoubleBuffered = true;
            IntegralHeight = false;
            ItemHeight = Font.Height + 8;
            // 默认底/字色取主题；调用方（ps1）可以按具体对话框再覆盖
            BackColor = ThemePalette.PopupBg;
            ForeColor = ThemePalette.PopupText;
        }

        protected override void OnFontChanged(EventArgs e)
        {
            base.OnFontChanged(e);
            ItemHeight = Font.Height + 8;
        }

        protected override void OnDrawItem(DrawItemEventArgs e)
        {
            if (e.Index < 0 || e.Index >= Items.Count) return;
            Graphics g = e.Graphics;
            Rectangle b = e.Bounds;
            bool sel = (e.State & DrawItemState.Selected) == DrawItemState.Selected;

            using (SolidBrush bg = new SolidBrush(sel ? ThemePalette.PopupHotBg : BackColor))
                g.FillRectangle(bg, b);
            if (sel)
            {
                using (SolidBrush bar = new SolidBrush(ThemePalette.PopupAccent))
                    g.FillRectangle(bar, b.X, b.Y, 3, b.Height);
            }

            string text = Convert.ToString(Items[e.Index]);
            // 文本框留出右边余量：EndEllipsis 只有在宽度真实受限时才生效，
            // 给一个超大矩形再配 NoClipping 反而永远不省略。
            Rectangle tr = new Rectangle(b.X + 9, b.Y + 1, Math.Max(10, b.Width - 16), b.Height - 1);
            TextRenderer.DrawText(g, text, Font, tr,
                sel ? ThemePalette.PopupAccent : ForeColor,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter |
                TextFormatFlags.NoPrefix | TextFormatFlags.EndEllipsis | TextFormatFlags.SingleLine);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
        }

        protected override void WndProc(ref Message m)
        {
            const int WM_ERASEBKGND = 0x0014;
            const int WM_PAINT = 0x000F;
            if (m.Msg == WM_PAINT)
            {
                base.WndProc(ref m);
                // ListBox 在自己的 WndProc 里处理 WM_PAINT，根本不调用 OnPaint，
                // 所以主题描边只能在这里补：paint 之后再画一遍边框，压在内容最上层。
                // （早期版本写在 OnPaint 里，结果描边从来没出现过——ItemHeight 之外全是裸背景。）
                IntPtr hdc = m.LParam;
                if (hdc != IntPtr.Zero)
                {
                    using (Graphics g = Graphics.FromHdc(hdc))
                    using (Pen p = new Pen(ThemePalette.FieldEdge, 1f))
                        g.DrawRectangle(p, 0, 0, Width - 1, Height - 1);
                }
                return;
            }
            if (m.Msg == WM_ERASEBKGND)
            {
                using (Graphics g = Graphics.FromHdc(m.WParam)) g.Clear(BackColor);
                m.Result = (IntPtr)1;
                return;
            }
            base.WndProc(ref m);
        }
    }

    // 带勾选的主题列表：复选框自己画（暗底方框 + 金色对勾），不用系统蓝方块
    public class ThemedCheckedListBox : CheckedListBox
    {
        public int CheckBoxSize = 14;

        public ThemedCheckedListBox()
        {
            DrawMode = DrawMode.OwnerDrawFixed;
            BorderStyle = BorderStyle.None;
            DoubleBuffered = true;
            IntegralHeight = false;
            ItemHeight = Font.Height + 8;
            // 默认底/字色取主题；调用方（ps1）可以按具体对话框再覆盖
            BackColor = ThemePalette.PopupBg;
            ForeColor = ThemePalette.PopupText;
        }

        protected override void OnFontChanged(EventArgs e)
        {
            base.OnFontChanged(e);
            ItemHeight = Font.Height + 8;
        }

        protected override void OnDrawItem(DrawItemEventArgs e)
        {
            if (e.Index < 0 || e.Index >= Items.Count) return;
            Graphics g = e.Graphics;
            Rectangle b = e.Bounds;
            bool sel = (e.State & DrawItemState.Selected) == DrawItemState.Selected;

            using (SolidBrush bg = new SolidBrush(sel ? ThemePalette.PopupHotBg : BackColor))
                g.FillRectangle(bg, b);

            // 自绘复选框
            int sz = Math.Max(10, CheckBoxSize);
            int by = b.Y + (b.Height - sz) / 2;
            int bx = b.X + 8;
            Rectangle box = new Rectangle(bx, by, sz, sz);
            using (SolidBrush bb = new SolidBrush(ThemePalette.MenuBg))
                g.FillRectangle(bb, box);
            using (Pen p = new Pen(ThemePalette.EdgeDefault, 1f))
                g.DrawRectangle(p, box);
            if (GetItemChecked(e.Index))
            {
                using (Pen p = new Pen(ThemePalette.PopupAccent, 2f))
                {
                    p.StartCap = LineCap.Round;
                    p.EndCap = LineCap.Round;
                    g.DrawLines(p, new Point[] {
                        new Point(bx + 3, by + sz / 2),
                        new Point(bx + sz / 2 - 1, by + sz - 4),
                        new Point(bx + sz - 3, by + 3) });
                }
            }

            string text = Convert.ToString(Items[e.Index]);
            Rectangle tr = new Rectangle(bx + sz + 8, b.Y + 1, Math.Max(10, b.Width - bx - sz - 20), b.Height - 1);
            TextRenderer.DrawText(g, text, Font, tr, ForeColor,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter |
                TextFormatFlags.NoPrefix | TextFormatFlags.EndEllipsis | TextFormatFlags.SingleLine);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
        }

        protected override void WndProc(ref Message m)
        {
            const int WM_ERASEBKGND = 0x0014;
            const int WM_PAINT = 0x000F;
            if (m.Msg == WM_PAINT)
            {
                base.WndProc(ref m);
                // 同 ThemedListBox：CheckedListBox 也不走 OnPaint，描边只能在这里补
                IntPtr hdc = m.LParam;
                if (hdc != IntPtr.Zero)
                {
                    using (Graphics g = Graphics.FromHdc(hdc))
                    using (Pen p = new Pen(ThemePalette.FieldEdge, 1f))
                        g.DrawRectangle(p, 0, 0, Width - 1, Height - 1);
                }
                return;
            }
            if (m.Msg == WM_ERASEBKGND)
            {
                using (Graphics g = Graphics.FromHdc(m.WParam)) g.Clear(BackColor);
                m.Result = (IntPtr)1;
                return;
            }
            base.WndProc(ref m);
        }
    }

    // 游戏清单行：封面 sid / url 直接挂在行对象上。
    // 原来是用 Add-Member 挂到 SubItems[1] 上，每行两次 PSObject 包装（62 行 = 124 次），
    // 加上绘制时每格一次 PSObject.Properties 反射查询，填充和滚动都被拖慢。
    public class GameRowItem : ListViewItem
    {
        public string CoverSid = "";
        public string CoverUrl = "";
        public GameRowItem() : base() { }
        public GameRowItem(string text) : base(text) { }
    }

    // 游戏清单专用：整行自绘全部在 C# 里做。
    // 以前每一格都回调一次 PowerShell 脚本块（8 列 × 可见 13 行 ≈ 104 次/帧，
    // 实测 0.40ms/次 → 每次重绘约 42ms），滚动一步就卡一下；搬进 C# 后同一帧只要几毫秒。
    // 画面与原来的 PowerShell 绘制逻辑逐项一致：底色、行线、各列字色、封面缩略图、选中金条。
    public class GameListView : ListView
    {
        public Color NormalRowColor = Color.FromArgb(25, 19, 29);
        public Color AlternateRowColor = Color.FromArgb(36, 27, 40);
        public Color SelectedRowColor = Color.FromArgb(54, 41, 58);

        // 主题色：脚本按当前皮肤注入（对应 $C_*）
        public Color GoldColor  = Color.FromArgb(226, 188, 112);
        public Color NeonColor  = Color.FromArgb(176, 120, 188);
        public Color Neon2Color = Color.FromArgb(122, 184, 190);
        public Color GreyColor  = Color.FromArgb(159, 153, 183);
        public Color InkColor   = Color.FromArgb(233, 231, 246);
        public Color WhiteColor = Color.FromArgb(237, 233, 245);
        public Color LineColor  = Color.FromArgb(58, 52, 86);
        public Color WarnColor  = Color.FromArgb(214, 120, 128);  // 缺主程序 / 目录不在
        public Color SlotInk    = Color.FromArgb(214, 206, 220);  // 编号列
        public Color DimGold    = Color.FromArgb(214, 178, 112);  // 补丁「?」

        // 封面内存缓存：脚本把 $script:CoverCache 直接赋进来
        public System.Collections.Hashtable Covers;

        private Pen _rowPen;
        private int _rowPenKey;
        private Dictionary<int, SolidBrush> _brushes = new Dictionary<int, SolidBrush>();

        public GameListView()
        {
            DoubleBuffered = true;
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
        }

        private Pen RowPen()
        {
            int key = Color.FromArgb(22, LineColor.R, LineColor.G, LineColor.B).ToArgb();
            if (_rowPen == null || _rowPenKey != key)
            {
                if (_rowPen != null) { _rowPen.Dispose(); }
                _rowPen = new Pen(Color.FromArgb(22, LineColor.R, LineColor.G, LineColor.B), 1);
                _rowPenKey = key;
            }
            return _rowPen;
        }

        private SolidBrush BrushFor(Color c)
        {
            int k = c.ToArgb();
            SolidBrush b;
            if (!_brushes.TryGetValue(k, out b))
            {
                b = new SolidBrush(c);
                _brushes[k] = b;
            }
            return b;
        }

        protected override void OnDrawItem(DrawListViewItemEventArgs e)
        {
            // Details 视图的背景、分隔线和文字全部在 DrawSubItem 中完成。
            // 鼠标热跟踪时 Win32 可能只额外回调 DrawItem；这里不能铺底色，
            // 否则会把已经由子列画好的文字抹掉，表现为悬停闪空或丢状态字。
            e.DrawDefault = false;
        }

        protected override void OnDrawSubItem(DrawListViewSubItemEventArgs e)
        {
            // 注意：这里刻意不调用 base.OnDrawSubItem —— 那会回调 PowerShell 侧的
            // add_DrawSubItem 脚本块，正是要绕开的开销。
            e.DrawDefault = false;
            ListViewItem it = e.Item;
            int col = e.ColumnIndex;
            Rectangle rc = e.Bounds;
            Graphics g = e.Graphics;

            string txt = (col == 0) ? it.Text : it.SubItems[col].Text;

            Color bg;
            if (it.Selected) { bg = SelectedRowColor; }
            else if ((it.Index % 2) == 1) { bg = AlternateRowColor; }
            else { bg = NormalRowColor; }

            g.FillRectangle(BrushFor(bg), rc);
            g.DrawLine(RowPen(), rc.X, rc.Bottom - 1, rc.Right, rc.Bottom - 1);

            // 状态列按业务桶上色；游戏名做主文本，编号/数值降为次级灰
            Color ink;
            if (col == 0)
            {
                string stateKey = "";
                if (it.SubItems.Count > 0 && it.SubItems[0].Tag != null) { stateKey = it.SubItems[0].Tag.ToString(); }
                if (it.Selected) { ink = GoldColor; }
                else if (stateKey == "日文原文") { ink = GoldColor; }
                else if (stateKey == "已是中文") { ink = Neon2Color; }
                else if (stateKey == "undetected") { ink = NeonColor; }
                else if (stateKey == "noexe" || stateKey == "unmounted") { ink = WarnColor; }
                else { ink = GreyColor; }
            }
            else if (col == 3) { ink = it.Selected ? GoldColor : WhiteColor; }
            else if (col == 2) { ink = it.Selected ? InkColor : SlotInk; }
            else { ink = it.Selected ? InkColor : GreyColor; }

            // 「补丁」列单独上色：有=金、确认没有=灰、名字对不上=暗金
            if (col == 1)
            {
                string pvk = "";
                if (it.SubItems.Count > 1 && it.SubItems[1].Tag != null) { pvk = it.SubItems[1].Tag.ToString(); }
                if (pvk == "1") { ink = GoldColor; }
                else if (pvk == "-1") { ink = DimGold; }
                else if (pvk == "0") { ink = GreyColor; }
            }

            TextFormatFlags fl = TextFormatFlags.VerticalCenter | TextFormatFlags.Left |
                                 TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix;
            Rectangle r2 = new Rectangle(rc.X + 6, rc.Y, rc.Width - 10, rc.Height);

            // 「补丁」列如果已经缓存到封面，就先画 20px 宽的缩略图，文字往右让位
            if (col == 1)
            {
                GameRowItem row = it as GameRowItem;
                if (row != null && row.CoverSid.Length > 0 && Covers != null && Covers.ContainsKey(row.CoverSid))
                {
                    Image im = Covers[row.CoverSid] as Image;
                    if (im != null && im.Width > 0 && im.Height > 0)
                    {
                        double ih = (double)(rc.Height - 4);
                        double iw = ih * im.Width / im.Height;
                        if (iw > 22) { iw = 22; }
                        InterpolationMode oldIm = g.InterpolationMode;
                        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                        g.DrawImage(im, (float)(rc.X + 4), (float)(rc.Y + 2), (float)iw, (float)ih);
                        g.InterpolationMode = oldIm;
                        r2.X = (int)(rc.X + 4 + iw + 4);
                        r2.Width = (int)(rc.Width - iw - 14);
                    }
                }
            }

            TextRenderer.DrawText(g, txt, this.Font, r2, ink, fl);

            if (it.Selected && col == 0)
            {
                g.FillRectangle(BrushFor(GoldColor), 0, rc.Y + 3, 3, rc.Height - 6);
            }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                if (_rowPen != null) { _rowPen.Dispose(); _rowPen = null; }
                foreach (KeyValuePair<int, SolidBrush> kv in _brushes) { kv.Value.Dispose(); }
                _brushes.Clear();
            }
            base.Dispose(disposing);
        }
    }

    // ---- 游戏列表的性能辅助 ----
    public static class GameListPerf
    {
        // 与 PowerShell 版 Find-TransFiles 同口径：深度 2 以内、匹配三个通配的文件数（按路径去重）。
        // 原来每个目录要跑 3 次 Get-ChildItem -Recurse -Depth 2；这里一次目录遍历搞定。
        public static int CountTransFiles(string dir)
        {
            if (string.IsNullOrEmpty(dir)) { return 0; }
            int n = 0;
            try
            {
                if (!System.IO.Directory.Exists(dir)) { return 0; }
                n += CountIn(dir);
                string[] l1 = System.IO.Directory.GetDirectories(dir);
                foreach (string d1 in l1)
                {
                    n += CountIn(d1);
                    string[] l2;
                    try { l2 = System.IO.Directory.GetDirectories(d1); } catch { continue; }
                    foreach (string d2 in l2) { n += CountIn(d2); }
                }
            }
            catch { }
            return n;
        }

        private static int CountIn(string dir)
        {
            int n = 0;
            string[] files;
            try { files = System.IO.Directory.GetFiles(dir); } catch { return 0; }
            foreach (string f in files)
            {
                if (IsTransName(System.IO.Path.GetFileName(f))) { n++; }
            }
            return n;
        }

        private static bool IsTransName(string name)
        {
            if (name.StartsWith("ManualTransFile", StringComparison.OrdinalIgnoreCase) &&
                name.EndsWith(".json", StringComparison.OrdinalIgnoreCase)) { return true; }
            if (name.EndsWith("_translated.json", StringComparison.OrdinalIgnoreCase)) { return true; }
            if (name.EndsWith(".trans", StringComparison.OrdinalIgnoreCase)) { return true; }
            return false;
        }
    }

    // ---- 封面下载：放到线程池，UI 线程只做「读磁盘已有文件」这件快事 ----
    // 原来在 UI 线程上跑 Invoke-WebRequest，一张图 130~180ms，几十张连着来就是
    // 「打开列表后卡住一两秒、滚动也一顿一顿」。
    public static class CoverStore
    {
        private static readonly Dictionary<string, int> _state = new Dictionary<string, int>();  // 0=下载中 1=成功 2=失败
        private static readonly object _lock = new object();

        static CoverStore()
        {
            try
            {
                System.Net.SecurityProtocolType cur = System.Net.ServicePointManager.SecurityProtocol;
                if ((cur & System.Net.SecurityProtocolType.Tls12) == 0)
                {
                    System.Net.ServicePointManager.SecurityProtocol = cur | System.Net.SecurityProtocolType.Tls12;
                }
            }
            catch { }
        }

        // -1 = 没发起过；0 = 下载中；1 = 成功；2 = 失败
        public static int StateOf(string sid)
        {
            if (string.IsNullOrEmpty(sid)) { return 2; }
            lock (_lock)
            {
                int v;
                return _state.TryGetValue(sid, out v) ? v : -1;
            }
        }

        public static bool TryBegin(string sid, string url, string savePath)
        {
            if (string.IsNullOrEmpty(sid) || string.IsNullOrEmpty(url) || string.IsNullOrEmpty(savePath)) { return false; }
            lock (_lock)
            {
                if (_state.ContainsKey(sid)) { return false; }
                _state[sid] = 0;
            }
            string u2 = url.Replace("packages/normal_", "packages/thumb_");
            System.Threading.ThreadPool.QueueUserWorkItem(delegate(object o)
            {
                try
                {
                    System.Net.HttpWebRequest req = (System.Net.HttpWebRequest)System.Net.WebRequest.Create(u2);
                    req.UserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/120.0 Safari/537.36";
                    req.Referer = "https://2dfan.com/";
                    req.Timeout = 15000;
                    req.ReadWriteTimeout = 15000;
                    using (System.Net.WebResponse resp = req.GetResponse())
                    using (System.IO.Stream rs = resp.GetResponseStream())
                    using (System.IO.FileStream fs = System.IO.File.Create(savePath))
                    {
                        rs.CopyTo(fs);
                    }
                    lock (_lock) { _state[sid] = 1; }
                }
                catch
                {
                    try { if (System.IO.File.Exists(savePath)) { System.IO.File.Delete(savePath); } } catch { }
                    lock (_lock) { _state[sid] = 2; }
                }
            });
            return true;
        }
    }

    // ---- 主题滚动条：把 ListView 自带的系统滚动条换成同一套暗色皮肤 ----
    // 系统那条是浅灰的，跟暗底界面完全不像样；这里改成细轨道 + 圆角滑块 + 上下小箭头。
    // 它是盖在原生滚动条上面的同尺寸控件，所以列表的列宽、留白、滚动范围一点不变；
    // 交互照旧：拖滑块、点轨道翻页、点箭头走一行、滚轮照常转给列表。
    public class ThemedScrollBar : Control
    {
        [StructLayout(LayoutKind.Sequential)]
        private struct NRect { public int L, T, R, B; }

        [StructLayout(LayoutKind.Sequential)]
        private struct NScrollInfo
        {
            public int cbSize, fMask, nMin, nMax, nPage;
            public int nPos, nTrackPos;
            public int nDirection;
            public IntPtr hwndScroll, hwndTrack, hwndThumb;
            public int nScrollMin, nScrollMax, nScrollPage;
            public NRect rcViewport, rcTrack, rcThumb;
        }

        [DllImport("user32.dll")]
        private static extern int GetScrollInfo(IntPtr hWnd, int nBar, ref NScrollInfo lpsi, int flags);
        [DllImport("user32.dll")]
        private static extern IntPtr SendMessage(IntPtr hWnd, int msg, IntPtr wParam, IntPtr lParam);

        private const int SB_VERT = 1;
        private const int SBM_GETALL = 0x10;
        private const int LVM_ENSUREVISIBLE = 0x1013;
        private const int WM_MOUSEWHEEL = 0x020A;

        private ListView _target;
        private bool _hoverThumb, _hoverUp, _hoverDown, _dragging;
        private int _grabOffset;     // 按下时指针在滑块里的相对位置
        private int _lastPos = -1;   // 上次读到的列表首行号
        private int _lastSbW = -1;   // 上次算到的原生滚动条宽度
        private Color _lastThemeKey; // 上次绘制时的滚动条配色（换肤后要重画）
        private float _scale = -1f;
        private Timer _sync;

        public ListView Target
        {
            get { return _target; }
            set
            {
                if (_target != null) { _target.Resize -= OnTargetResize; }
                _target = value;
                if (_target != null) { _target.Resize += OnTargetResize; }
                RefreshGeometry();
            }
        }

        public ThemedScrollBar()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            SetStyle(ControlStyles.Selectable, false);
            TabStop = false;
            // 初始不显示：等列表把手柄和真实宽度准备好，由 RefreshGeometry 定位后再显形，
            // 免得挂上去的第一帧以默认尺寸出现在左上角。
            Visible = false;
            SetBounds(0, 0, 0, 0);
            _sync = new Timer();
            _sync.Interval = 90;
            _sync.Tick += delegate { SyncState(); };
            _sync.Start();
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                if (_sync != null) { _sync.Stop(); _sync.Dispose(); _sync = null; }
                if (_target != null) { _target.Resize -= OnTargetResize; _target = null; }
            }
            base.Dispose(disposing);
        }

        float Scale()
        {
            if (_scale > 0f) return _scale;
            try { using (Graphics g = CreateGraphics()) { _scale = g.DpiX / 96f; } }
            catch { _scale = 1f; }
            if (_scale <= 0.3f) _scale = 1f;
            return _scale;
        }

        // 列表的滚动量是“行”为单位：直接问系统要，滑块和实际滚动永远对得上
        bool ReadScroll(out int pos, out int max, out int page)
        {
            pos = 0; max = 0; page = 0;
            if (_target == null || _target.IsDisposed || !_target.IsHandleCreated) return false;
            NScrollInfo si = new NScrollInfo();
            si.cbSize = Marshal.SizeOf(typeof(NScrollInfo));
            si.fMask = 0x1 | 0x2 | 0x4 | 0x10 | 0x20;
            try { GetScrollInfo(_target.Handle, SB_VERT, ref si, SBM_GETALL); }
            catch { return false; }
            pos = si.nPos; max = si.nMax; page = si.nPage;
            return true;
        }

        int TopIndex() { int p, m, g; return ReadScroll(out p, out m, out g) ? p : 0; }
        int MaxTopIndex() { int p, m, g; if (!ReadScroll(out p, out m, out g)) return 1; int t = m - g + 1; return t < 1 ? 1 : t; }
        int VisibleRows() { int p, m, g; if (!ReadScroll(out p, out m, out g)) return 1; return g + 1; }

        int ArrowH() { return (int)Math.Round(13 * Scale()); }

        Rectangle ThumbRect()
        {
            int arrow = ArrowH();
            int railTop = arrow, railBottom = Height - arrow;
            int railLen = railBottom - railTop;
            if (railLen < 8 || Width < 8) return Rectangle.Empty;
            int pos, max, page;
            ReadScroll(out pos, out max, out page);
            int contentRows = max + 1; if (contentRows < 1) contentRows = 1;
            int visible = page + 1;   if (visible < 1) visible = 1;
            double frac = (double)visible / contentRows;
            if (frac > 1.0) frac = 1.0;
            int thumbLen = (int)Math.Round(railLen * frac);
            int minLen = (int)Math.Round(26 * Scale());
            if (thumbLen < minLen) thumbLen = minLen;
            if (thumbLen > railLen) thumbLen = railLen;
            int travel = railLen - thumbLen;
            int mt = max - page + 1; if (mt < 1) mt = 1;
            double p = (double)pos / mt;
            if (p > 1.0) p = 1.0; if (p < 0.0) p = 0.0;
            int top = railTop + (int)Math.Round(travel * p);
            int w = Math.Max(5, (int)Math.Round(7 * Scale()));
            int x = (Width - w) / 2;
            return new Rectangle(x, top, w, thumbLen);
        }

        void EnsureVisible(int index)
        {
            if (_target == null || _target.IsDisposed || !_target.IsHandleCreated) return;
            SendMessage(_target.Handle, LVM_ENSUREVISIBLE, (IntPtr)index, IntPtr.Zero);
        }

        // 定位到指定首行：EnsureVisible 只会“最少滚动”，往下走要先去底再回拉，才能落准
        void ScrollToTop(int target)
        {
            if (_target == null || _target.IsDisposed) return;
            int count = _target.Items.Count;
            if (count <= 0) return;
            int cur = TopIndex();
            if (target < 0) target = 0;
            if (target > count - 1) target = count - 1;
            if (target == cur) return;
            if (target <= cur) EnsureVisible(target);
            else { EnsureVisible(count - 1); EnsureVisible(target); }
        }

        void ScrollLines(int n) { ScrollToTop(TopIndex() + n); }
        void ScrollPages(int n) { ScrollToTop(TopIndex() + n * VisibleRows()); }

        internal static GraphicsPath RoundRect(Rectangle r, int rad)
        {
            GraphicsPath p = new GraphicsPath();
            int d = rad * 2;
            if (d <= 0) { p.AddRectangle(r); return p; }
            if (d > r.Width) d = r.Width;
            if (d > r.Height) d = r.Height;
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        internal static void DrawChevron(Graphics g, int cx, int cy, bool up, bool hot, float scale)
        {
            float d = scale > 0.1f ? scale : 1f;
            int w = (int)Math.Round(7 * d);
            int h = (int)Math.Round(4 * d);
            Color c = hot ? ThemePalette.ScrollArrowHot : ThemePalette.ScrollArrow;
            using (Pen pen = new Pen(Color.FromArgb(hot ? 255 : 215, c), Math.Max(1.6f, (float)(1.8 * d))))
            {
                pen.StartCap = LineCap.Round;
                pen.EndCap = LineCap.Round;
                if (up)
                {
                    g.DrawLine(pen, cx - w, cy + h / 2, cx, cy - h / 2);
                    g.DrawLine(pen, cx, cy - h / 2, cx + w, cy + h / 2);
                }
                else
                {
                    g.DrawLine(pen, cx - w, cy - h / 2, cx, cy + h / 2);
                    g.DrawLine(pen, cx, cy + h / 2, cx + w, cy - h / 2);
                }
            }
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;

            // 底色跟列表一致，把原生那条浅灰完全盖住
            Color bg = (_target != null && !_target.IsDisposed) ? _target.BackColor : BackColor;
            using (SolidBrush sb = new SolidBrush(bg))
                g.FillRectangle(sb, ClientRectangle);

            if (Width < 9 || Height < 34) return;
            int arrow = ArrowH();
            int railTop = arrow, railBottom = Height - arrow;
            int railLen = railBottom - railTop;
            if (railLen < 10) return;
            int cx = Width / 2;

            // 轨道：一条细的圆角凹槽，只提示可滚动范围，不抢滑块的视觉
            int railW = Math.Max(2, (int)Math.Round(3 * Scale()));
            Rectangle rail = new Rectangle(cx - railW / 2, railTop, railW, railLen);
            using (GraphicsPath rp = RoundRect(rail, railW / 2))
            using (SolidBrush rb = new SolidBrush(Color.FromArgb(150, ThemePalette.ScrollRail)))
                g.FillPath(rb, rp);

            // 滑块：常态比轨道明显亮一档，悬停再提亮，拖动转主题金
            Rectangle tr = ThumbRect();
            if (tr.Width > 0)
            {
                Color tc = _dragging ? ThemePalette.ScrollThumbAct
                         : (_hoverThumb ? ThemePalette.ScrollThumbHot : ThemePalette.ScrollThumb);
                using (GraphicsPath path = RoundRect(tr, tr.Width / 2))
                using (SolidBrush tb = new SolidBrush(tc))
                {
                    g.FillPath(tb, path);
                }
            }

            DrawChevron(g, cx, arrow / 2, true, _hoverUp, Scale());
            DrawChevron(g, cx, Height - arrow / 2, false, _hoverDown, Scale());
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button != MouseButtons.Left) return;
            if (_target == null || _target.IsDisposed) return;
            int arrow = ArrowH();
            Rectangle tr = ThumbRect();
            if (tr.Width > 0 && tr.Contains(e.X, e.Y))
            {
                _dragging = true;
                _grabOffset = e.Y - tr.Top;
                Capture = true;
                Invalidate();
                return;
            }
            if (e.Y < arrow) { ScrollLines(-1); return; }
            if (e.Y > Height - arrow) { ScrollLines(1); return; }
            // 轨道空白：上半页翻上，下半页翻下
            if (tr.Width > 0 && e.Y < tr.Top) ScrollPages(-1); else ScrollPages(1);
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            if (_dragging) { DragTo(e.Y); return; }
            int arrow = ArrowH();
            Rectangle tr = ThumbRect();
            bool ht = tr.Width > 0 && tr.Contains(e.X, e.Y);
            bool hu = e.Y < arrow;
            bool hd = e.Y > Height - arrow;
            if (ht != _hoverThumb || hu != _hoverUp || hd != _hoverDown)
            {
                _hoverThumb = ht; _hoverUp = hu; _hoverDown = hd;
                Invalidate();
            }
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            base.OnMouseUp(e);
            if (_dragging) { _dragging = false; Capture = false; Invalidate(); }
        }

        protected override void OnMouseWheel(MouseEventArgs e)
        {
            base.OnMouseWheel(e);
            if (_target == null || _target.IsDisposed || !_target.IsHandleCreated) return;
            if (e.Delta == 0) return;
            long wp = ((long)(e.Delta & 0xFFFF)) << 16;
            SendMessage(_target.Handle, WM_MOUSEWHEEL, (IntPtr)wp, IntPtr.Zero);
        }

        void DragTo(int mouseY)
        {
            int arrow = ArrowH();
            int railTop = arrow, railBottom = Height - arrow;
            Rectangle tr = ThumbRect();
            if (tr.Height <= 0 || railBottom - railTop <= 0) return;
            int newTop = mouseY - _grabOffset;
            int maxTop = railBottom - tr.Height;
            if (newTop < railTop) newTop = railTop;
            if (newTop > maxTop) newTop = maxTop;
            int travel = Math.Max(1, maxTop - railTop);
            double frac = (double)(newTop - railTop) / travel;
            int target = (int)Math.Round(frac * MaxTopIndex());
            ScrollToTop(target);
        }

        void OnTargetResize(object sender, EventArgs e) { RefreshGeometry(); }

        // 列表被换到别的容器时（Format-SecondaryListView 会把列表重新包一层），
        // 覆盖层跟着一起搬过去；不搬的话它会留在旧容器里，贴错位置也盖不住原生那条浅灰条。
        void EnsureHost()
        {
            if (_target == null || _target.IsDisposed) return;
            Control host = _target.Parent;
            if (host == null || host == Parent) return;
            try
            {
                Control old = Parent;
                if (old != null) old.Controls.Remove(this);
                host.Controls.Add(this);
                host.Controls.SetChildIndex(this, 0);
                BringToFront();
            }
            catch { }
        }

        // 跟着列表走：原生滚动条出现/消失、窗口拉伸时，本控件的位置和宽度跟着变
        public void RefreshGeometry()
        {
            if (_target == null || _target.IsDisposed || !_target.IsHandleCreated) return;
            EnsureHost();
            // 必须和列表同父容器，坐标才在同一套里；还没挂上去就等布局完再算
            if (_target.Parent == null || _target.Parent != Parent) return;
            int sbw = _target.Width - _target.ClientSize.Width;
            if (sbw <= 0)
            {
                _lastSbW = 0;
                if (Visible) Visible = false;
                return;
            }
            _lastSbW = sbw;
            Rectangle want = new Rectangle(_target.Right - sbw, _target.Top, sbw, _target.Height);
            if (Bounds != want) Bounds = want;
            if (!Visible) Visible = true;
            Invalidate();
        }

        void SyncState()
        {
            if (_target == null || _target.IsDisposed) return;
            EnsureHost();
            if (!_target.IsHandleCreated) return;
            // 换肤后 ThemePalette 是静态字段，这里对比一下颜色，变了就重画，
            // 否则滚动条会留着上一套主题的旧颜色。
            Color key = ThemePalette.ScrollThumb;
            if (key != _lastThemeKey) { _lastThemeKey = key; Invalidate(); }
            int sbw = _target.Width - _target.ClientSize.Width;
            if (sbw != _lastSbW) { RefreshGeometry(); return; }
            int pos = TopIndex();
            if (pos != _lastPos) { _lastPos = pos; Invalidate(); }
        }
    }

    // ---- 主题下拉选择器：顶掉 ComboBox 的系统皮肤 ----
    // 系统 ComboBox 在 Win10/11 下那个下拉箭头是浅灰按钮，展开列表还带系统蓝高亮和白色系统滚动条，
    // 跟暗底界面完全不是一套语言。这里整块自己画：字段是圆角暗底 + 金色 chevron，
    // 弹出层是暗色列表（悬停金条 + 细圆角滚动指示），选中语义和 ComboBox 保持一致。
    public class ThemedComboBox : Control
    {
        private List<string> _items = new List<string>();
        private int _selectedIndex = -1;
        private bool _hover, _pressed, _open;
        private float _scale = -1f;
        private ThemedComboPopup _popup;
        private DateTime _suppressUntil = DateTime.MinValue;
        private int _autoWCache = -1;
        private int _autoWItems = -1;

        public event EventHandler SelectedIndexChanged;

        public List<string> Items { get { return _items; } }

        public int SelectedIndex
        {
            get { return _selectedIndex; }
            set
            {
                int v = value;
                if (v < -1) v = -1;
                if (v >= _items.Count) v = _items.Count - 1;
                // 索引没变就不抛事件：跟 ComboBox 一样，避免上层自己赋值时把自己绕进去
                if (_selectedIndex == v) { Invalidate(); return; }
                _selectedIndex = v;
                Invalidate();
                EventHandler h = SelectedIndexChanged;
                if (h != null) h(this, EventArgs.Empty);
            }
        }

        public string SelectedItem
        {
            get { return (_selectedIndex >= 0 && _selectedIndex < _items.Count) ? _items[_selectedIndex] : null; }
        }

        public override string Text
        {
            get { string s = SelectedItem; return s != null ? s : base.Text; }
            set
            {
                int i = _items.IndexOf(value);
                if (i >= 0) SelectedIndex = i;
                else base.Text = value;
            }
        }

        public ThemedComboBox()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            SetStyle(ControlStyles.Selectable, true);
            TabStop = true;
            Cursor = Cursors.Hand;
            BackColor = ThemePalette.ParentFallback;
        }

        // 收起状态下，字段里要完整显示某段文字，最少得有多宽？
        // 算法跟 OnPaint 里画文本的那套一致（同样的左内边距、同样的箭头区宽度），
        // 这样不论系统 DPI 是 100% 还是 150%，字都不会被省略号截掉。
        public int MeasureContentWidth(string text)
        {
            if (string.IsNullOrEmpty(text)) return 0;
            int tw = TextRenderer.MeasureText(text, Font).Width;
            float d = ScaleFactor();
            int padL = Math.Max(6, (int)Math.Round(8 * d));
            int chevW = (int)Math.Round(22 * d);
            return tw + padL + chevW + 6;
        }

        // 所有条目里最宽的那个需要多宽；maxWidth <= 0 表示不封顶。
        // 按条目数缓存：标签清单可能有上千条，拖窗口时反复量会很卡。
        public int AutoWidthForItems(int maxWidth)
        {
            if (_autoWItems != _items.Count)
            {
                int w = 0;
                for (int i = 0; i < _items.Count; i++)
                {
                    int t = MeasureContentWidth(_items[i]);
                    if (t > w) w = t;
                }
                _autoWCache = w;
                _autoWItems = _items.Count;
            }
            int v = _autoWCache;
            if (maxWidth > 0 && v > maxWidth) v = maxWidth;
            return v;
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                try { if (_popup != null && !_popup.IsDisposed) _popup.CloseSelf(); } catch { }
                _popup = null;
            }
            base.Dispose(disposing);
        }

        public float ScaleFactor()
        {
            if (_scale > 0f) return _scale;
            try { using (Graphics g = CreateGraphics()) { _scale = g.DpiX / 96f; } }
            catch { _scale = 1f; }
            if (_scale <= 0.3f) _scale = 1f;
            return _scale;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;

            using (SolidBrush sb = new SolidBrush(ThemePalette.ParentFallback))
                g.FillRectangle(sb, ClientRectangle);

            Rectangle r = new Rectangle(0, 0, Width - 1, Height - 1);
            if (r.Width < 8 || r.Height < 12) return;
            float d = ScaleFactor();
            int rad = Math.Max(2, (int)Math.Round(4 * d));

            Color bg = Enabled ? ThemePalette.FieldBg
                     : Color.FromArgb(120, ThemePalette.FieldBg.R, ThemePalette.FieldBg.G, ThemePalette.FieldBg.B);
            using (GraphicsPath p = ThemedScrollBar.RoundRect(r, rad))
            using (SolidBrush b = new SolidBrush(bg))
                g.FillPath(b, p);

            Color edge = ThemePalette.FieldEdge;
            if (!Enabled) edge = Color.FromArgb(90, ThemePalette.FieldEdge.R, ThemePalette.FieldEdge.G, ThemePalette.FieldEdge.B);
            else if (_open) edge = ThemePalette.EdgeActive;
            else if (_pressed || _hover) edge = ThemePalette.EdgeHover;
            using (GraphicsPath p = ThemedScrollBar.RoundRect(r, rad))
            using (Pen pen = new Pen(edge, 1f))
                g.DrawPath(pen, p);

            string txt = SelectedItem;
            if (!string.IsNullOrEmpty(txt))
            {
                int padL = Math.Max(6, (int)Math.Round(8 * d));
                int chevW = (int)Math.Round(22 * d);
                int textW = Math.Max(10, Width - padL - chevW - 4);
                Rectangle tr = new Rectangle(padL, 0, textW, Height);
                Color tc = Enabled ? ThemePalette.FieldText : ThemePalette.DisabledIndex;
                TextRenderer.DrawText(g, txt, Font, tr, tc,
                    TextFormatFlags.Left | TextFormatFlags.VerticalCenter |
                    TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine);
            }

            int cw = (int)Math.Round(22 * d);
            int cx = Width - cw / 2 - (int)Math.Round(2 * d);
            int cy = Height / 2;
            ThemedScrollBar.DrawChevron(g, cx, cy, false, _hover || _open, d);
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button != MouseButtons.Left) return;
            if (!Enabled) return;
            try { Focus(); } catch { }
            TogglePopup();
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            bool h = Enabled;
            if (h != _hover) { _hover = h; Invalidate(); }
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            base.OnMouseLeave(e);
            if (_hover) { _hover = false; Invalidate(); }
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            base.OnMouseUp(e);
            if (_pressed) { _pressed = false; Invalidate(); }
        }

        protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
        {
            bool open = (_popup != null && !_popup.IsDisposed);
            if (!open)
            {
                if (keyData == Keys.Down || keyData == Keys.Up)
                {
                    if (_items.Count > 0)
                    {
                        int next = _selectedIndex + (keyData == Keys.Down ? 1 : -1);
                        if (next < 0) next = 0;
                        if (next >= _items.Count) next = _items.Count - 1;
                        SelectedIndex = next;
                    }
                    return true;
                }
                if (keyData == Keys.Enter || keyData == Keys.Space) { TogglePopup(); return true; }
                if (keyData == Keys.Escape) { ClosePopup(); return true; }
            }
            return base.ProcessCmdKey(ref msg, keyData);
        }

        public void ClosePopup()
        {
            if (_popup != null && !_popup.IsDisposed) { try { _popup.CloseSelf(); } catch { } }
        }

        // 验收截图用：直接把下拉面板弹出来
        public void ShowPopup()
        {
            if (_popup != null && !_popup.IsDisposed) return;
            TogglePopup();
        }

        void TogglePopup()
        {
            if (_popup != null && !_popup.IsDisposed) { ClosePopup(); return; }
            if (_items.Count == 0) return;
            // 刚被“点到外面”关掉的那一下不要再弹回来，否则点一下会开合两次
            if ((DateTime.Now - _suppressUntil).TotalMilliseconds < 250) return;

            _popup = new ThemedComboPopup(this, _items, _selectedIndex);
            Form owner = FindForm();
            if (owner != null) { try { _popup.Owner = owner; } catch { } }
            _popup.ItemPicked += delegate(int idx) { SelectedIndex = idx; };
            _popup.PopupClosed += delegate(object s, EventArgs e)
            {
                ThemedComboPopup p = s as ThemedComboPopup;
                if (p != null && p.ClosedByOutsideClick) _suppressUntil = DateTime.Now;
                _popup = null;
                _open = false;
                _pressed = false;
                Invalidate();
                try { Focus(); } catch { }
            };
            Point below = PointToScreen(new Point(0, Height));
            Point above = PointToScreen(new Point(0, 0));
            _popup.ShowAt(below, above);
            _open = true;
            _pressed = true;
            Invalidate();
        }
    }

    // ---- 主题下拉弹出层：暗色列表 + 金色高亮 + 细圆角滚动指示 ----
    // 整个列表自己画，不再用系统 ListBox：系统那个是白底蓝高亮，还自带一条白滚动条。
    public class ThemedComboPopup : Form
    {
        private ThemedComboBox _owner;
        private List<string> _items;
        private int _selected, _hover = -1;
        private int _rowH = 24;
        private int _first = 0;
        private int _maxRows = 12;
        private bool _ready, _drag;
        private int _dragOff;
        private int _thumbTop, _thumbLen, _railTop, _railBot;

        public event Action<int> ItemPicked;
        public event EventHandler PopupClosed;
        public bool ClosedByOutsideClick { get; private set; }

        public ThemedComboPopup(ThemedComboBox owner, List<string> items, int selected)
        {
            _owner = owner;
            _items = new List<string>(items);
            _selected = selected;
            FormBorderStyle = FormBorderStyle.None;
            ShowInTaskbar = false;
            StartPosition = FormStartPosition.Manual;
            KeyPreview = true;
            BackColor = ThemePalette.PopupBg;
            Font = owner.Font;
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            DoubleBuffered = true;
        }

        public void ShowAt(Point below, Point above)
        {
            LayoutPopup();
            Rectangle area = Screen.FromPoint(below).WorkingArea;
            Point p = below;
            // 下面放不下就翻到上面去
            if (below.Y + Height > area.Bottom && above.Y - Height >= area.Top)
                p = new Point(below.X, above.Y - Height);
            Location = p;
            Show();
            Activate();
            Focus();
        }

        void LayoutPopup()
        {
            float d = _owner.ScaleFactor();
            _rowH = Math.Max(18, (int)Math.Round(24 * d));
            int rows = Math.Min(_items.Count, _maxRows);
            int h = Math.Max(_rowH, rows * _rowH) + 2;
            int w = _owner.Width;
            int maxText = 0;
            for (int i = 0; i < _items.Count; i++)
            {
                string s = _items[i];
                if (string.IsNullOrEmpty(s)) continue;
                int tw = TextRenderer.MeasureText(s, Font).Width;
                if (tw > maxText) maxText = tw;
            }
            int want = maxText + (int)Math.Round(30 * d);
            if (want > w) w = want;
            int cap = (int)Math.Round(340 * d);
            if (w > cap) w = cap;
            Width = w;
            Height = h;
            ApplyRegion();
        }

        void ApplyRegion()
        {
            try
            {
                using (GraphicsPath p = ThemedScrollBar.RoundRect(new Rectangle(0, 0, Width, Height), 6))
                    Region = new Region(p);
            }
            catch { }
        }

        int VisibleRows()
        {
            int v = (Height - 2) / _rowH;
            if (v < 1) v = 1;
            if (v > _items.Count) v = _items.Count;
            return v;
        }

        int ClampFirst(int v)
        {
            int maxFirst = Math.Max(0, _items.Count - VisibleRows());
            if (v < 0) v = 0;
            if (v > maxFirst) v = maxFirst;
            return v;
        }

        int RowAt(int y)
        {
            int i = _first + (y - 1) / _rowH;
            if (i < 0 || i >= _items.Count) return -1;
            return i;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;

            Rectangle r = new Rectangle(0, 0, Width - 1, Height - 1);
            using (GraphicsPath p = ThemedScrollBar.RoundRect(r, 6))
            using (SolidBrush b = new SolidBrush(ThemePalette.PopupBg))
                g.FillPath(b, p);
            using (GraphicsPath p = ThemedScrollBar.RoundRect(r, 6))
            using (Pen pen = new Pen(ThemePalette.FieldEdge, 1f))
                g.DrawPath(pen, p);

            int visible = VisibleRows();
            _first = ClampFirst(_first);
            bool hasScroll = _items.Count > visible;
            int listW = hasScroll ? Width - 14 : Width - 2;

            for (int i = 0; i < visible; i++)
            {
                int idx = _first + i;
                if (idx >= _items.Count) break;
                Rectangle row = new Rectangle(1, 1 + i * _rowH, listW, _rowH);
                bool hot = (idx == _hover);
                bool sel = (idx == _selected);
                if (hot || sel)
                {
                    using (SolidBrush b = new SolidBrush(ThemePalette.PopupHotBg))
                        g.FillRectangle(b, row);
                    using (SolidBrush b = new SolidBrush(ThemePalette.PopupAccent))
                        g.FillRectangle(b, new Rectangle(row.X, row.Y + 2, 3, row.Height - 4));
                }
                string txt = _items[idx] ?? "";
                Rectangle tr = new Rectangle(row.X + 9, row.Y, row.Width - 14, row.Height);
                Color tc = sel ? ThemePalette.PopupAccent : ThemePalette.PopupText;
                TextRenderer.DrawText(g, txt, Font, tr, tc,
                    TextFormatFlags.Left | TextFormatFlags.VerticalCenter |
                    TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine);
            }

            if (hasScroll) DrawScroll(g, visible);
        }

        void DrawScroll(Graphics g, int visible)
        {
            float d = _owner.ScaleFactor();
            int railTop = 6, railBot = Height - 7;
            int railLen = railBot - railTop;
            if (railLen < 10) return;
            int cx = Width - (int)Math.Round(7 * d);
            int railW = Math.Max(2, (int)Math.Round(3 * d));
            Rectangle rail = new Rectangle(cx - railW / 2, railTop, railW, railLen);
            using (GraphicsPath rp = ThemedScrollBar.RoundRect(rail, railW / 2))
            using (SolidBrush rb = new SolidBrush(Color.FromArgb(150, ThemePalette.ScrollRail)))
                g.FillPath(rb, rp);

            double frac = (double)visible / Math.Max(1, _items.Count);
            int len = (int)Math.Round(railLen * frac);
            int minLen = (int)Math.Round(24 * d);
            if (len < minLen) len = minLen;
            if (len > railLen) len = railLen;
            int travel = railLen - len;
            int maxFirst = Math.Max(0, _items.Count - visible);
            double pp = maxFirst > 0 ? (double)_first / maxFirst : 0.0;
            int top = railTop + (int)Math.Round(travel * pp);
            _railTop = railTop; _railBot = railBot; _thumbTop = top; _thumbLen = len;
            int w = Math.Max(4, (int)Math.Round(6 * d));
            Rectangle tr = new Rectangle(cx - w / 2, top, w, len);
            using (GraphicsPath tp = ThemedScrollBar.RoundRect(tr, w / 2))
            using (SolidBrush tb = new SolidBrush(_drag ? ThemePalette.ScrollThumbAct : ThemePalette.ScrollThumb))
                g.FillPath(tb, tp);
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            if (_drag) { DragThumb(e.Y); return; }
            int i = RowAt(e.Y);
            if (i != _hover) { _hover = i; Invalidate(); }
            Cursor = (i >= 0) ? Cursors.Hand : Cursors.Default;
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button != MouseButtons.Left) return;
            try { Focus(); } catch { }
            if (_thumbLen > 0)
            {
                float d = _owner.ScaleFactor();
                int cx = Width - (int)Math.Round(7 * d);
                Rectangle tr = new Rectangle(cx - 5, _thumbTop, 10, _thumbLen);
                if (tr.Contains(e.X, e.Y)) { _drag = true; _dragOff = e.Y - _thumbTop; Invalidate(); return; }
            }
            int i = RowAt(e.Y);
            if (i >= 0)
            {
                Action<int> h = ItemPicked;
                if (h != null) h(i);
                CloseSelf();
            }
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            base.OnMouseUp(e);
            if (_drag) { _drag = false; Invalidate(); }
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            base.OnMouseLeave(e);
            if (_drag) return;
            if (_hover != -1) { _hover = -1; Invalidate(); }
        }

        protected override void OnMouseWheel(MouseEventArgs e)
        {
            base.OnMouseWheel(e);
            if (e.Delta == 0) return;
            int step = e.Delta > 0 ? -3 : 3;
            _first = ClampFirst(_first + step);
            Invalidate();
        }

        protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
        {
            switch (keyData)
            {
                case Keys.Escape:
                    CloseSelf();
                    return true;
                case Keys.Up:
                    MoveHover(-1);
                    return true;
                case Keys.Down:
                    MoveHover(1);
                    return true;
                case Keys.Home:
                    SetHover(0);
                    return true;
                case Keys.End:
                    SetHover(_items.Count - 1);
                    return true;
                case Keys.Enter:
                case Keys.Space:
                    {
                        int i = _hover >= 0 ? _hover : _selected;
                        if (i >= 0)
                        {
                            Action<int> h = ItemPicked;
                            if (h != null) h(i);
                            CloseSelf();
                        }
                        return true;
                    }
            }
            return base.ProcessCmdKey(ref msg, keyData);
        }

        void MoveHover(int delta)
        {
            int i = _hover >= 0 ? _hover : _selected;
            i += delta;
            if (i < 0) i = 0;
            if (i >= _items.Count) i = _items.Count - 1;
            SetHover(i);
        }

        void SetHover(int i)
        {
            if (i < 0) i = 0;
            if (i >= _items.Count) i = _items.Count - 1;
            _hover = i;
            int visible = VisibleRows();
            if (i < _first) _first = i;
            else if (i >= _first + visible) _first = i - visible + 1;
            _first = ClampFirst(_first);
            Invalidate();
        }

        void DragThumb(int y)
        {
            int travel = _railBot - _railTop - _thumbLen;
            if (travel <= 0) return;
            int top = y - _dragOff - _railTop;
            if (top < 0) top = 0;
            if (top > travel) top = travel;
            int maxFirst = Math.Max(0, _items.Count - VisibleRows());
            _first = (int)Math.Round((double)top / travel * maxFirst);
            _first = ClampFirst(_first);
            Invalidate();
        }

        public void CloseSelf()
        {
            try { if (!IsDisposed) Close(); } catch { }
        }

        protected override void OnShown(EventArgs e)
        {
            base.OnShown(e);
            _ready = true;
        }

        protected override void OnDeactivate(EventArgs e)
        {
            base.OnDeactivate(e);
            // 焦点跑到别处（点到外面、切窗口）就收起，跟系统下拉一样
            if (_ready) { ClosedByOutsideClick = true; CloseSelf(); }
        }

        protected override void OnFormClosed(FormClosedEventArgs e)
        {
            base.OnFormClosed(e);
            EventHandler h = PopupClosed;
            if (h != null) h(this, EventArgs.Empty);
        }
    }

    // ---- 安全消息泵：只处理"已经排好队"的消息，不等新消息 ----
    // Application.DoEvents() 内部用 GetMessage 阻塞等下一条消息，
    // 碰上跑马灯进度条 / 呼吸动画这类持续产消息的计时器，队列永远排不空，
    // DoEvents 就永远返回不了 —— 表现为界面停在"正在检索"，后面的调用再也执行不到。
    // 这里改成 PeekMessage：把当前排队的消息处理完就返回，不等新消息。
    public static class ScarletPump
    {
        [StructLayout(LayoutKind.Sequential)]
        private struct MSG
        {
            public IntPtr hwnd;
            public uint message;
            public IntPtr wParam;
            public IntPtr lParam;
            public uint time;
            public Point pt;
        }

        [DllImport("user32.dll")] private static extern bool PeekMessage(out MSG lpMsg, IntPtr hWnd, uint wMsgFilterMin, uint wMsgFilterMax, uint wRemoveMsg);
        [DllImport("user32.dll")] private static extern bool TranslateMessage(ref MSG lpMsg);
        [DllImport("user32.dll")] private static extern IntPtr DispatchMessage(ref MSG lpMsg);
        [DllImport("user32.dll")] private static extern void PostQuitMessage(uint nExitCode);

        private const uint PM_REMOVE = 0x0001;
        private const uint WM_QUIT = 0x0012;

        public static void Drain(int maxMessages = 800)
        {
            MSG msg;
            int n = 0;
            while (n < maxMessages && PeekMessage(out msg, IntPtr.Zero, 0, 0, PM_REMOVE))
            {
                if (msg.message == WM_QUIT) { PostQuitMessage(0); break; }
                TranslateMessage(ref msg);
                DispatchMessage(ref msg);
                n++;
            }
        }
    }
}
