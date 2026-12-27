using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Web.Script.Serialization;
using System.Windows.Forms;

namespace Scarlet.Rig
{
    // ---------- JSON 序列化模型 ----------
    public class JV2
    {
        public double x;
        public double y;
        public JV2() { }
        public JV2(double a, double b) { x = a; y = b; }
    }
    public class JBase
    {
        public int w;
        public int h;
        public string asset_dir;
    }
    public class JBone
    {
        public string id;
        public string name;
        public string parent;
        public JV2 head;
        public JV2 tail;
        public double pose_rot;
        public JV2 pose_offset;
        public double pose_scale;
    }
    public class JPart
    {
        public string id;
        public string file;
        public string bone;
        public JV2 pivot;
        public JV2 placement;
        public int order;
        public bool visible;
    }
    public class JDoc
    {
        public JBase Base;
        public List<JBone> bones;
        public List<JPart> parts;
    }

    // ---------- 运行时模型 ----------
    public class RigBone
    {
        public string Id;
        public string Name;
        public string Parent;
        public PointF Head;
        public PointF Tail;
        public float PoseRot;
        public PointF PoseOffset;
        public float PoseScale;
        public RigBone() { PoseOffset = new PointF(0, 0); PoseScale = 1f; }
    }
    public class RigPart
    {
        public string Id;
        public string File;
        public string BoneId;
        public PointF Pivot;
        public PointF Placement;
        public int Order;
        public bool Visible;
        public Bitmap Img;
    }

    public class BoneEditorForm : Form
    {
        private string assetDir;
        private int W = 856;
        private int H = 810;

        private List<RigBone> bones = new List<RigBone>();
        private List<RigPart> parts = new List<RigPart>();
        private Dictionary<string, RigBone> boneMap = new Dictionary<string, RigBone>();
        private Dictionary<string, PointF> worldHead = new Dictionary<string, PointF>();
        private Dictionary<string, float> worldRot = new Dictionary<string, float>();

        private RigBone selBone;
        private RigPart selPart;

        private Panel canvas;
        private ListBox lstBones;
        private ListBox lstParts;
        private TrackBar tbRot;
        private TrackBar tbOffX;
        private TrackBar tbOffY;
        private TrackBar tbScale;
        private Label lblRot;
        private Label lblOff;
        private Label lblScale;
        private ToolStrip tool;

        private float scale = 1f;
        private PointF off = new PointF(0, 0);

        private bool placing = false;
        private PointF placeHead;
        private enum DragMode { None, Head, Tail, Body };
        private DragMode drag = DragMode.None;
        private PointF dragLast;

        private int boneSeq = 0;
        private int partSeq = 0;

        public BoneEditorForm(string dir)
        {
            assetDir = dir;
            Text = "真红网道 · 2D 骨骼编辑器";
            Width = 1200;
            Height = 780;
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = Color.FromArgb(28, 28, 32);

            BuildToolbar();
            BuildSidePanels();

            canvas = new Panel();
            canvas.Dock = DockStyle.Fill;
            canvas.BackColor = Color.FromArgb(18, 18, 22);
            canvas.Paint += new PaintEventHandler(OnCanvasPaint);
            canvas.Resize += delegate { Fit(); canvas.Invalidate(); };
            canvas.MouseDown += new MouseEventHandler(OnMouseDown);
            canvas.MouseMove += new MouseEventHandler(OnMouseMove);
            canvas.MouseUp += new MouseEventHandler(OnMouseUp);
            canvas.MouseDoubleClick += new MouseEventHandler(OnMouseDblClick);
            Controls.Add(canvas);

            LoadDefaultBody();
            UpdateBoneList();
            UpdatePartList();
        }

        // ================= 界面搭建 =================
        private void BuildToolbar()
        {
            tool = new ToolStrip();
            tool.BackColor = Color.FromArgb(38, 38, 44);
            tool.GripStyle = ToolStripGripStyle.Hidden;

            AddTool("载入整图", OnLoadImage);
            AddTool("载入分层件", OnLoadParts);
            tool.Items.Add(new ToolStripSeparator());
            AddTool("新增骨", OnAddBone);
            AddTool("删除骨", OnDeleteBone);
            AddTool("设为父骨", OnSetParent);
            AddTool("复位姿态", OnResetPose);
            tool.Items.Add(new ToolStripSeparator());
            AddTool("绑定部件", OnBindPart);
            AddTool("解绑部件", OnUnbindPart);
            tool.Items.Add(new ToolStripSeparator());
            AddTool("保存 JSON", OnSaveJson);
            AddTool("读取 JSON", OnOpenJson);
            AddTool("退出", delegate { Close(); });

            Controls.Add(tool);
        }

        private void AddTool(string text, EventHandler h)
        {
            ToolStripButton b = new ToolStripButton(text);
            b.ForeColor = Color.FromArgb(230, 226, 214);
            b.DisplayStyle = ToolStripItemDisplayStyle.Text;
            b.Click += h;
            tool.Items.Add(b);
        }

        private void BuildSidePanels()
        {
            SplitContainer split = new SplitContainer();
            split.Dock = DockStyle.Right;
            split.Width = 320;
            split.SplitterDistance = 150;
            split.BackColor = Color.FromArgb(30, 30, 36);

            // 骨骼列
            Panel bonePanel = new Panel();
            bonePanel.Dock = DockStyle.Fill;
            Label bl = new Label();
            bl.Text = "骨骼（选中后在画布拖关节/尾端）";
            bl.ForeColor = Color.FromArgb(200, 196, 186);
            bl.Dock = DockStyle.Top;
            bl.Height = 22;
            lstBones = new ListBox();
            lstBones.Dock = DockStyle.Fill;
            lstBones.BackColor = Color.FromArgb(22, 22, 26);
            lstBones.ForeColor = Color.FromArgb(230, 226, 214);
            lstBones.SelectedIndexChanged += delegate { OnBoneSelected(); };
            bonePanel.Controls.Add(lstBones);
            bonePanel.Controls.Add(bl);

            // 部件列 + 姿态滑条
            Panel partPanel = new Panel();
            partPanel.Dock = DockStyle.Fill;
            Label pl = new Label();
            pl.Text = "部件（选中后绑定到骨骼）";
            pl.ForeColor = Color.FromArgb(200, 196, 186);
            pl.Dock = DockStyle.Top;
            pl.Height = 22;
            lstParts = new ListBox();
            lstParts.Dock = DockStyle.Top;
            lstParts.Height = 150;
            lstParts.BackColor = Color.FromArgb(22, 22, 26);
            lstParts.ForeColor = Color.FromArgb(230, 226, 214);
            lstParts.SelectedIndexChanged += delegate { OnPartSelected(); };

            Panel pose = new Panel();
            pose.Dock = DockStyle.Fill;
            pose.BackColor = Color.FromArgb(30, 30, 36);

            lblRot = MakePoseLabel(pose, "旋转", 10);
            tbRot = MakePoseTrack(pose, 36, -180, 180, 0);
            tbRot.ValueChanged += delegate { ApplyPose(); };

            lblOff = MakePoseLabel(pose, "平移", 64);
            tbOffX = MakePoseTrack(pose, 88, -200, 200, 0);
            tbOffX.ValueChanged += delegate { ApplyPose(); };
            tbOffY = MakePoseTrack(pose, 116, -200, 200, 0);
            tbOffY.ValueChanged += delegate { ApplyPose(); };

            lblScale = MakePoseLabel(pose, "缩放", 144);
            tbScale = MakePoseTrack(pose, 168, 20, 200, 100);
            tbScale.ValueChanged += delegate { ApplyPose(); };

            partPanel.Controls.Add(pose);
            partPanel.Controls.Add(lstParts);
            partPanel.Controls.Add(pl);

            split.Panel1.Controls.Add(bonePanel);
            split.Panel2.Controls.Add(partPanel);
            Controls.Add(split);
        }

        private Label MakePoseLabel(Panel p, string text, int top)
        {
            Label l = new Label();
            l.Text = text;
            l.ForeColor = Color.FromArgb(200, 196, 186);
            l.Left = 8; l.Top = top; l.Width = 300;
            p.Controls.Add(l);
            return l;
        }
        private TrackBar MakePoseTrack(Panel p, int top, int min, int max, int val)
        {
            TrackBar t = new TrackBar();
            t.Minimum = min; t.Maximum = max; t.Value = val;
            t.Left = 8; t.Top = top; t.Width = 280;
            t.TickFrequency = 20;
            p.Controls.Add(t);
            return t;
        }

        // ================= 默认素材 =================
        private void LoadDefaultBody()
        {
            if (string.IsNullOrEmpty(assetDir)) return;
            string body = Path.Combine(assetDir, "身体_无翼.png");
            if (!File.Exists(body)) body = Path.Combine(assetDir, "身体_立绘.png");
            if (File.Exists(body))
            {
                Bitmap bm = LoadBmp(body);
                if (bm != null)
                {
                    W = bm.Width; H = bm.Height;
                    AddPart(bm, body, "p_body", new PointF(0, 0));
                    parts[parts.Count - 1].Pivot = new PointF(W / 2f, H / 2f);
                }
            }
        }

        private Bitmap LoadBmp(string path)
        {
            try
            {
                byte[] bytes = File.ReadAllBytes(path);
                MemoryStream ms = new MemoryStream(bytes);
                Bitmap b = new Bitmap(ms);
                ms.Dispose();
                return new Bitmap(b);
            }
            catch { return null; }
        }

        private RigPart AddPart(Bitmap img, string file, string id, PointF placement)
        {
            RigPart p = new RigPart();
            p.Id = id;
            p.File = file;
            p.BoneId = "";
            p.Img = img;
            p.Placement = placement;
            p.Pivot = new PointF(placement.X + img.Width / 2f, placement.Y + img.Height / 2f);
            p.Order = parts.Count;
            p.Visible = true;
            parts.Add(p);
            return p;
        }

        // ================= 工具函数 =================
        private static PointF Add(PointF a, PointF b) { return new PointF(a.X + b.X, a.Y + b.Y); }
        private static PointF Sub(PointF a, PointF b) { return new PointF(a.X - b.X, a.Y - b.Y); }
        private static PointF Rotate(PointF v, float rad)
        {
            float c = (float)Math.Cos(rad);
            float s = (float)Math.Sin(rad);
            return new PointF(v.X * c - v.Y * s, v.X * s + v.Y * c);
        }
        private static float Deg2Rad(float d) { return d * (float)Math.PI / 180f; }
        private static float Rad2Deg(float r) { return r * 180f / (float)Math.PI; }

        private void Fit()
        {
            if (canvas == null) return;
            float pw = canvas.ClientSize.Width;
            float ph = canvas.ClientSize.Height;
            scale = Math.Min(pw / W, ph / H);
            if (scale <= 0) scale = 1f;
            off = new PointF((pw - W * scale) / 2f, (ph - H * scale) / 2f);
        }
        private PointF ToCanvas(Point p) { return new PointF((p.X - off.X) / scale, (p.Y - off.Y) / scale); }
        private PointF ToScreen(PointF c) { return new PointF(c.X * scale + off.X, c.Y * scale + off.Y); }

        private RigBone FindBone(string id)
        {
            if (string.IsNullOrEmpty(id)) return null;
            RigBone b;
            boneMap.TryGetValue(id, out b);
            return b;
        }

        // ================= 世界变换 =================
        private void ComputeWorld()
        {
            boneMap.Clear();
            foreach (RigBone b in bones) boneMap[b.Id] = b;
            worldHead.Clear();
            worldRot.Clear();
            List<RigBone> roots = bones.FindAll(delegate(RigBone b) { return string.IsNullOrEmpty(b.Parent); });
            foreach (RigBone r in roots) Walk(r, null, new PointF(0, 0), 0f);
        }

        private void Walk(RigBone b, RigBone parent, PointF pHead, float pRot)
        {
            float rest = (float)Math.Atan2(b.Tail.Y - b.Head.Y, b.Tail.X - b.Head.X);
            float wr = pRot + rest + Deg2Rad(b.PoseRot);
            PointF wh;
            if (parent == null)
            {
                wh = Add(b.Head, b.PoseOffset);
            }
            else
            {
                PointF local = Sub(b.Head, parent.Head);
                PointF rot = Rotate(local, pRot);
                wh = Add(Add(pHead, rot), b.PoseOffset);
            }
            worldHead[b.Id] = wh;
            worldRot[b.Id] = wr;

            List<RigBone> kids = bones.FindAll(delegate(RigBone c) { return c.Parent == b.Id; });
            foreach (RigBone k in kids) Walk(k, b, wh, wr);
        }

        // ================= 画布绘制 =================
        private void OnCanvasPaint(object sender, PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.Clear(Color.FromArgb(18, 18, 22));
            Fit();
            ComputeWorld();

            // 网格底
            using (Pen grid = new Pen(Color.FromArgb(34, 34, 40)))
            {
                for (int x = 0; x <= W; x += 50)
                {
                    PointF a = ToScreen(new PointF(x, 0));
                    PointF b = ToScreen(new PointF(x, H));
                    g.DrawLine(grid, a, b);
                }
                for (int y = 0; y <= H; y += 50)
                {
                    PointF a = ToScreen(new PointF(0, y));
                    PointF b = ToScreen(new PointF(W, y));
                    g.DrawLine(grid, a, b);
                }
            }

            List<RigPart> ordered = parts.FindAll(delegate(RigPart p) { return p.Visible; });
            ordered.Sort(delegate(RigPart a, RigPart b) { return a.Order.CompareTo(b.Order); });

            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            foreach (RigPart p in ordered) DrawPart(g, p);

            DrawBones(g);
        }

        private void DrawPart(Graphics g, RigPart p)
        {
            if (p.Img == null) return;
            RigBone bone = FindBone(p.BoneId);
            g.ResetTransform();

            if (bone == null || !worldHead.ContainsKey(bone.Id))
            {
                g.DrawImage(p.Img, p.Placement.X, p.Placement.Y);
                return;
            }

            PointF wh = worldHead[bone.Id];
            float wr = worldRot[bone.Id];
            float rest = (float)Math.Atan2(bone.Tail.Y - bone.Head.Y, bone.Tail.X - bone.Head.X);
            float delta = wr - rest;
            PointF d = Sub(p.Pivot, bone.Head);
            PointF dr = Rotate(d, delta);
            PointF target = Add(wh, dr);
            float deg = Rad2Deg(delta);

            float ipx = p.Pivot.X - p.Placement.X;
            float ipy = p.Pivot.Y - p.Placement.Y;

            g.TranslateTransform(target.X, target.Y);
            g.RotateTransform(deg);
            g.ScaleTransform(bone.PoseScale, bone.PoseScale);
            g.TranslateTransform(-ipx, -ipy);
            g.DrawImage(p.Img, p.Placement.X, p.Placement.Y);
            g.ResetTransform();
        }

        private void DrawBones(Graphics g)
        {
            foreach (RigBone b in bones)
            {
                bool sel = (b == selBone);
                Pen pen = new Pen(sel ? Color.FromArgb(235, 90, 90) : Color.FromArgb(150, 180, 220), sel ? 2.4f : 1.6f);
                PointF h = ToScreen(b.Head);
                PointF t = ToScreen(b.Tail);
                g.DrawLine(pen, h, t);

                Brush headBrush = sel ? Brushes.OrangeRed : Brushes.DeepSkyBlue;
                g.FillEllipse(headBrush, h.X - 5, h.Y - 5, 10, 10);
                g.FillEllipse(Brushes.LightGray, t.X - 3, t.Y - 3, 6, 6);

                Font f = new Font("微软雅黑", 8f);
                g.DrawString(b.Name, f, Brushes.White, h.X + 8, h.Y - 8);
                pen.Dispose(); f.Dispose();
            }
        }

        // ================= 鼠标交互 =================
        private RigBone HitBone(PointF c)
        {
            foreach (RigBone b in bones)
            {
                if (Dist(c, b.Head) < 7) return b;
                if (Dist(c, b.Tail) < 6) return b;
                if (DistToSeg(c, b.Head, b.Tail) < 7) return b;
            }
            return null;
        }

        private static float Dist(PointF a, PointF b)
        {
            return (float)Math.Sqrt((a.X - b.X) * (a.X - b.X) + (a.Y - b.Y) * (a.Y - b.Y));
        }
        private static float DistToSeg(PointF p, PointF a, PointF b)
        {
            PointF ab = Sub(b, a);
            float len2 = ab.X * ab.X + ab.Y * ab.Y;
            if (len2 < 1e-6) return Dist(p, a);
            float t = ((p.X - a.X) * ab.X + (p.Y - a.Y) * ab.Y) / len2;
            t = Math.Max(0, Math.Min(1, t));
            PointF proj = new PointF(a.X + t * ab.X, a.Y + t * ab.Y);
            return Dist(p, proj);
        }

        private void OnMouseDown(object sender, MouseEventArgs e)
        {
            PointF c = ToCanvas(e.Location);

            if (placing)
            {
                if (placeHead.IsEmpty)
                {
                    placeHead = c;
                }
                else
                {
                    RigBone b = new RigBone();
                    b.Id = "b" + (boneSeq++);
                    b.Name = "骨" + boneSeq;
                    b.Parent = selBone != null ? selBone.Id : "";
                    b.Head = placeHead;
                    b.Tail = c;
                    b.PoseOffset = new PointF(0, 0);
                    b.PoseScale = 1f;
                    bones.Add(b);
                    selBone = b;
                    placing = false;
                    placeHead = PointF.Empty;
                    UpdateBoneList();
                    canvas.Invalidate();
                }
                return;
            }

            RigBone hit = HitBone(c);
            if (hit != null)
            {
                selBone = hit;
                UpdateBoneList();
                if (Dist(c, hit.Head) < 7) drag = DragMode.Head;
                else if (Dist(c, hit.Tail) < 6) drag = DragMode.Tail;
                else drag = DragMode.Body;
                dragLast = c;
                SyncPoseSliders();
            }
            else
            {
                selBone = null;
                UpdateBoneList();
            }
            canvas.Invalidate();
        }

        private void OnMouseMove(object sender, MouseEventArgs e)
        {
            if (drag == DragMode.None || selBone == null) return;
            PointF c = ToCanvas(e.Location);
            PointF delta = Sub(c, dragLast);

            if (drag == DragMode.Head)
            {
                selBone.Head = Add(selBone.Head, delta);
                selBone.Tail = Add(selBone.Tail, delta);
            }
            else if (drag == DragMode.Body)
            {
                selBone.Head = Add(selBone.Head, delta);
                selBone.Tail = Add(selBone.Tail, delta);
            }
            else if (drag == DragMode.Tail)
            {
                selBone.Tail = c;
            }
            dragLast = c;
            canvas.Invalidate();
        }

        private void OnMouseUp(object sender, MouseEventArgs e)
        {
            drag = DragMode.None;
        }

        private void OnMouseDblClick(object sender, MouseEventArgs e)
        {
            RigBone hit = HitBone(ToCanvas(e.Location));
            if (hit != null)
            {
                string n = Prompt("重命名骨骼", hit.Name);
                if (!string.IsNullOrEmpty(n)) { hit.Name = n; UpdateBoneList(); canvas.Invalidate(); }
            }
        }

        // ================= 列表与选择 =================
        private void UpdateBoneList()
        {
            lstBones.BeginUpdate();
            lstBones.Items.Clear();
            foreach (RigBone b in bones)
            {
                string par = string.IsNullOrEmpty(b.Parent) ? "根" : b.Parent;
                lstBones.Items.Add(b.Name + "  [" + par + "]");
            }
            lstBones.EndUpdate();
            if (selBone != null) lstBones.SelectedIndex = bones.IndexOf(selBone);
        }

        private void UpdatePartList()
        {
            lstParts.BeginUpdate();
            lstParts.Items.Clear();
            foreach (RigPart p in parts)
            {
                string bn = string.IsNullOrEmpty(p.BoneId) ? "未绑定" : p.BoneId;
                string vis = p.Visible ? "显示" : "隐藏";
                lstParts.Items.Add(Path.GetFileName(p.File) + "  → " + bn + "  (" + vis + ")");
            }
            lstParts.EndUpdate();
            if (selPart != null) lstParts.SelectedIndex = parts.IndexOf(selPart);
        }

        private void OnBoneSelected()
        {
            if (lstBones.SelectedIndex >= 0 && lstBones.SelectedIndex < bones.Count)
            {
                selBone = bones[lstBones.SelectedIndex];
                SyncPoseSliders();
            }
            canvas.Invalidate();
        }

        private void OnPartSelected()
        {
            if (lstParts.SelectedIndex >= 0 && lstParts.SelectedIndex < parts.Count)
                selPart = parts[lstParts.SelectedIndex];
            canvas.Invalidate();
        }

        private void SyncPoseSliders()
        {
            if (selBone == null) return;
            tbRot.Value = Clamp(tbRot, (int)Math.Round(selBone.PoseRot));
            tbOffX.Value = Clamp(tbOffX, (int)Math.Round(selBone.PoseOffset.X));
            tbOffY.Value = Clamp(tbOffY, (int)Math.Round(selBone.PoseOffset.Y));
            tbScale.Value = Clamp(tbScale, (int)Math.Round(selBone.PoseScale * 100));
            UpdatePoseLabel();
        }

        private static int Clamp(TrackBar t, int v)
        {
            return Math.Max(t.Minimum, Math.Min(t.Maximum, v));
        }

        private void ApplyPose()
        {
            if (selBone == null) return;
            selBone.PoseRot = tbRot.Value;
            selBone.PoseOffset = new PointF(tbOffX.Value, tbOffY.Value);
            selBone.PoseScale = tbScale.Value / 100f;
            UpdatePoseLabel();
            canvas.Invalidate();
        }

        private void UpdatePoseLabel()
        {
            if (selBone == null) return;
            lblRot.Text = "旋转：" + selBone.PoseRot.ToString("0") + "°";
            lblOff.Text = "平移：X " + selBone.PoseOffset.X.ToString("0") + "  Y " + selBone.PoseOffset.Y.ToString("0");
            lblScale.Text = "缩放：" + (selBone.PoseScale * 100).ToString("0") + "%";
        }

        // ================= 按钮动作 =================
        private void OnAddBone(object sender, EventArgs e)
        {
            placing = true;
            placeHead = PointF.Empty;
            MessageBox.Show("在画布上先点骨关节位置，再点骨尾端。");
        }

        private void OnDeleteBone(object sender, EventArgs e)
        {
            if (selBone == null) return;
            foreach (RigPart p in parts) if (p.BoneId == selBone.Id) p.BoneId = "";
            bones.Remove(selBone);
            selBone = null;
            UpdateBoneList(); UpdatePartList();
            canvas.Invalidate();
        }

        private void OnSetParent(object sender, EventArgs e)
        {
            if (selBone == null) return;
            string pid = Prompt("父骨 ID（留空=根）", selBone.Parent);
            selBone.Parent = pid == null ? "" : pid.Trim();
            UpdateBoneList(); canvas.Invalidate();
        }

        private void OnResetPose(object sender, EventArgs e)
        {
            if (selBone == null) return;
            selBone.PoseRot = 0;
            selBone.PoseOffset = new PointF(0, 0);
            selBone.PoseScale = 1f;
            SyncPoseSliders();
            canvas.Invalidate();
        }

        private void OnBindPart(object sender, EventArgs e)
        {
            if (selPart == null) { MessageBox.Show("先在右侧选一个部件。"); return; }
            if (selBone == null) { MessageBox.Show("先在画布或骨骼列选一根骨骼。"); return; }
            selPart.BoneId = selBone.Id;
            // 部件枢轴默认对齐到骨首
            selPart.Pivot = selBone.Head;
            UpdatePartList(); canvas.Invalidate();
        }

        private void OnUnbindPart(object sender, EventArgs e)
        {
            if (selPart == null) return;
            selPart.BoneId = "";
            UpdatePartList(); canvas.Invalidate();
        }

        private void OnLoadImage(object sender, EventArgs e)
        {
            OpenFileDialog ofd = new OpenFileDialog();
            ofd.Filter = "图片|*.png;*.jpg;*.jpeg;*.bmp";
            if (ofd.ShowDialog() != DialogResult.OK) return;
            Bitmap bm = LoadBmp(ofd.FileName);
            if (bm == null) return;
            W = bm.Width; H = bm.Height;
            parts.Clear();
            AddPart(bm, ofd.FileName, "p0", new PointF(0, 0));
            parts[parts.Count - 1].Pivot = new PointF(W / 2f, H / 2f);
            UpdatePartList(); canvas.Invalidate();
        }

        private void OnLoadParts(object sender, EventArgs e)
        {
            OpenFileDialog ofd = new OpenFileDialog();
            ofd.Filter = "图片|*.png;*.jpg;*.jpeg;*.bmp";
            ofd.Multiselect = true;
            if (ofd.ShowDialog() != DialogResult.OK) return;
            foreach (string f in ofd.FileNames)
            {
                Bitmap bm = LoadBmp(f);
                if (bm == null) continue;
                PointF place = new PointF(0, 0);
                if (bm.Width != W || bm.Height != H)
                    place = new PointF((W - bm.Width) / 2f, (H - bm.Height) / 2f);
                AddPart(bm, f, "p" + (partSeq++), place);
            }
            UpdatePartList(); canvas.Invalidate();
        }

        // ================= JSON =================
        private string ResolveFile(string file)
        {
            if (File.Exists(file)) return file;
            if (!string.IsNullOrEmpty(assetDir))
            {
                string c = Path.Combine(assetDir, file);
                if (File.Exists(c)) return c;
            }
            return file;
        }

        private string RelOrAbs(string file)
        {
            if (!string.IsNullOrEmpty(assetDir) && file.StartsWith(assetDir, StringComparison.OrdinalIgnoreCase))
                return file.Substring(assetDir.Length).TrimStart('\\', '/');
            return file;
        }

        private void OnSaveJson(object sender, EventArgs e)
        {
            SaveFileDialog sfd = new SaveFileDialog();
            sfd.Filter = "JSON|*.json";
            sfd.FileName = "rig.json";
            if (sfd.ShowDialog() != DialogResult.OK) return;

            JDoc doc = new JDoc();
            doc.Base = new JBase();
            doc.Base.w = W; doc.Base.h = H; doc.Base.asset_dir = assetDir;
            doc.bones = new List<JBone>();
            foreach (RigBone b in bones)
            {
                JBone jb = new JBone();
                jb.id = b.Id; jb.name = b.Name; jb.parent = b.Parent;
                jb.head = new JV2(b.Head.X, b.Head.Y);
                jb.tail = new JV2(b.Tail.X, b.Tail.Y);
                jb.pose_rot = b.PoseRot;
                jb.pose_offset = new JV2(b.PoseOffset.X, b.PoseOffset.Y);
                jb.pose_scale = b.PoseScale;
                doc.bones.Add(jb);
            }
            doc.parts = new List<JPart>();
            foreach (RigPart p in parts)
            {
                JPart jp = new JPart();
                jp.id = p.Id; jp.file = RelOrAbs(p.File); jp.bone = p.BoneId;
                jp.pivot = new JV2(p.Pivot.X, p.Pivot.Y);
                jp.placement = new JV2(p.Placement.X, p.Placement.Y);
                jp.order = p.Order; jp.visible = p.Visible;
                doc.parts.Add(jp);
            }

            JavaScriptSerializer ser = new JavaScriptSerializer();
            string json = ser.Serialize(doc);
            File.WriteAllText(sfd.FileName, json, System.Text.Encoding.UTF8);
            MessageBox.Show("已保存：" + sfd.FileName);
        }

        private void OnOpenJson(object sender, EventArgs e)
        {
            OpenFileDialog ofd = new OpenFileDialog();
            ofd.Filter = "JSON|*.json";
            if (ofd.ShowDialog() != DialogResult.OK) return;
            try
            {
                string json = File.ReadAllText(ofd.FileName, System.Text.Encoding.UTF8);
                JavaScriptSerializer ser = new JavaScriptSerializer();
                JDoc doc = ser.Deserialize<JDoc>(json);
                if (doc.Base != null) { W = doc.Base.w; H = doc.Base.h; assetDir = doc.Base.asset_dir; }

                bones.Clear(); parts.Clear();
                if (doc.bones != null)
                {
                    foreach (JBone jb in doc.bones)
                    {
                        RigBone b = new RigBone();
                        b.Id = jb.id; b.Name = jb.name; b.Parent = jb.parent ?? "";
                        b.Head = new PointF((float)jb.head.x, (float)jb.head.y);
                        b.Tail = new PointF((float)jb.tail.x, (float)jb.tail.y);
                        b.PoseRot = (float)jb.pose_rot;
                        b.PoseOffset = new PointF((float)jb.pose_offset.x, (float)jb.pose_offset.y);
                        b.PoseScale = (float)jb.pose_scale;
                        bones.Add(b);
                    }
                }
                if (doc.parts != null)
                {
                    foreach (JPart jp in doc.parts)
                    {
                        string fp = ResolveFile(jp.file);
                        Bitmap bm = LoadBmp(fp);
                        if (bm == null) continue;
                        RigPart p = new RigPart();
                        p.Id = jp.id; p.File = fp; p.BoneId = jp.bone ?? "";
                        p.Pivot = new PointF((float)jp.pivot.x, (float)jp.pivot.y);
                        p.Placement = new PointF((float)jp.placement.x, (float)jp.placement.y);
                        p.Order = jp.order; p.Visible = jp.visible;
                        p.Img = bm;
                        parts.Add(p);
                    }
                }
                selBone = null; selPart = null;
                UpdateBoneList(); UpdatePartList();
                canvas.Invalidate();
                MessageBox.Show("已读取：" + ofd.FileName);
            }
            catch (Exception ex)
            {
                MessageBox.Show("读取失败：" + ex.Message);
            }
        }

        // ================= 简易输入框 =================
        private string Prompt(string title, string value)
        {
            Form f = new Form();
            f.Text = title;
            f.Width = 280; f.Height = 120;
            f.StartPosition = FormStartPosition.CenterParent;
            Label l = new Label(); l.Left = 10; l.Top = 10; l.Width = 250; l.Text = title;
            TextBox t = new TextBox(); t.Left = 10; t.Top = 32; t.Width = 240; t.Text = value;
            Button ok = new Button(); ok.Text = "确定"; ok.Left = 160; ok.Top = 60; ok.DialogResult = DialogResult.OK;
            f.Controls.Add(l); f.Controls.Add(t); f.Controls.Add(ok);
            f.AcceptButton = ok;
            if (f.ShowDialog(this) == DialogResult.OK) return t.Text;
            return null;
        }
    }
}
