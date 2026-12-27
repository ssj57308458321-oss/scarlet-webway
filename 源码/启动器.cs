using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

class Launcher
{
    static void Main(string[] args)
    {
        string dir = AppDomain.CurrentDomain.BaseDirectory;
        string ps1 = Path.Combine(dir, "图形界面.ps1");

        if (!File.Exists(ps1))
        {
            // 兜底：找目录下任何包含“图形界面”的 ps1
            string[] files = Directory.GetFiles(dir, "*.ps1");
            ps1 = null;
            foreach (string f in files)
            {
                if (Path.GetFileName(f).Contains("图形界面")) { ps1 = f; break; }
            }
            if (ps1 == null)
            {
                MessageBox.Show("找不到 图形界面.ps1。\n请把 exe 和脚本放在同一个文件夹里。",
                                "真红合集整理工具", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return;
            }
        }

        try
        {
            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = "powershell.exe";
            psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + ps1 + "\"";
            psi.WorkingDirectory = dir;
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            Process.Start(psi);
        }
        catch (Exception ex)
        {
            MessageBox.Show("启动失败：" + ex.Message, "真红合集整理工具",
                            MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }
}
