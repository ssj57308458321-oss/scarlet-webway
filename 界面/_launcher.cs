using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

public class Launcher {
    [STAThread]
    public static void Main(string[] args) {
        string dir = AppDomain.CurrentDomain.BaseDirectory;
        string ps1 = Path.Combine(dir, "图形界面.ps1");
        if (!File.Exists(ps1)) {
            MessageBox.Show("找不到 图形界面.ps1。\n请把 exe 和脚本放在同一个文件夹里。", "真红网道");
            return;
        }
        try {
            ProcessStartInfo psi = new ProcessStartInfo("powershell.exe",
                "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + ps1 + "\"");
            psi.WorkingDirectory = dir;
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            Process.Start(psi);
        } catch (Exception ex) {
            MessageBox.Show("启动失败：" + ex.Message, "真红网道");
        }
    }
}