using System;
using System.IO;
using System.Management.Automation;
using System.Management.Automation.Runspaces;
using System.Threading;
using System.Windows.Forms;

// 真红网道 宿主：在自身进程内跑 图形界面.ps1，
// 这样任务栏 / Alt+Tab 的图标就是本 exe 的图标，不会落到 powershell.exe 上。
public class Host
{
    static string _dir;

    static void Dump(string label, Exception ex)
    {
        try
        {
            string log = Path.Combine(_dir, "输出", "未处理异常.txt");
            Directory.CreateDirectory(Path.GetDirectoryName(log));
            File.AppendAllText(log,
                "时间: " + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + " [" + label + "]\n" +
                ex + "\n\n",
                new System.Text.UTF8Encoding(false));
        }
        catch { }
    }

    [STAThread]
    public static void Main(string[] args)
    {
        _dir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
        string ps1 = Path.Combine(_dir, "图形界面.ps1");
        if (!File.Exists(ps1))
        {
            MessageBox.Show("找不到 图形界面.ps1。\n请把 exe 和脚本放在同一个文件夹里。", "真红网道");
            return;
        }

        // C# 层全局兜底：UI 线程未处理异常 / 非 UI 线程未处理异常，都先落盘完整堆栈
        Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
        Application.ThreadException += (s, e) => Dump("UI线程", e.Exception);
        AppDomain.CurrentDomain.UnhandledException += (s, e) =>
            Dump("非UI线程", e.ExceptionObject as Exception);

        try
        {
            InitialSessionState iss = InitialSessionState.CreateDefault();
            iss.ThreadOptions = PSThreadOptions.ReuseThread;
            iss.ApartmentState = ApartmentState.STA;
            // 会话级绕过执行策略：目标机器默认 Restricted 时也能加载 ps1，不改系统设置
            iss.ExecutionPolicy = Microsoft.PowerShell.ExecutionPolicy.Bypass;
            using (Runspace rs = RunspaceFactory.CreateRunspace(iss))
            {
                rs.Open();
                rs.SessionStateProxy.Path.SetLocation(_dir);
                using (PowerShell ps = PowerShell.Create())
                {
                    ps.Runspace = rs;
                    ps.AddCommand(ps1);
                    // 透传命令行参数（验收模式 -ShotFind 等）：-Name 开关，-Name value 命名参数
                    for (int i = 0; i < args.Length; i++)
                    {
                        string a = args[i];
                        if (a.StartsWith("-") && a.Length > 1)
                        {
                            string name = a.Substring(1);
                            if (i + 1 < args.Length && !args[i + 1].StartsWith("-"))
                            {
                                ps.AddParameter(name, args[++i]);
                            }
                            else
                            {
                                ps.AddParameter(name, true);
                            }
                        }
                    }
                    ps.Invoke();
                }
                rs.Close();
            }
        }
        catch (Exception ex)
        {
            Dump("启动", ex);
            MessageBox.Show("启动失败：" + ex.Message, "真红网道");
        }
    }
}
