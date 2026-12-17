// 小启动器：双击后静默调用同目录下的 PowerShell 脚本，不显示任何控制台窗口。
//   ThemeSwitcher.exe            启动托盘切换器（ThemeTray.ps1）
//   ThemeSwitcher.exe toggle     立即在深色/浅色之间切换
//   ThemeSwitcher.exe dark|light|auto
using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

internal static class Launcher
{
    [STAThread]
    private static void Main(string[] args)
    {
        string baseDir = AppDomain.CurrentDomain.BaseDirectory;
        string script = "ThemeTray.ps1";
        string scriptArgs = string.Empty;

        if (args.Length > 0)
        {
            string mode = args[0].Trim().ToLowerInvariant();
            if (mode == "panel")
            {
                // 打开切换面板（桌面快捷方式用这个）
                script = "ThemePanel.ps1";
            }
            else if (mode == "settings")
            {
                // 启动托盘并直接弹出设置窗口
                scriptArgs = "-ShowSettings";
            }
            else if (mode == "toggle" || mode == "dark" || mode == "light" || mode == "auto")
            {
                script = "ThemeToggle.ps1";
                scriptArgs = "-Mode " + mode;
            }
        }

        string scriptPath = Path.Combine(baseDir, script);
        if (!File.Exists(scriptPath))
        {
            MessageBox.Show("找不到脚本文件：" + scriptPath + "\r\n\r\n请把启动器和 ThemeTray.ps1 等文件放在同一个文件夹里。",
                            "深色/浅色切换器", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return;
        }

        string psExe = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System),
                                    @"WindowsPowerShell\v1.0\powershell.exe");
        if (!File.Exists(psExe)) { psExe = "powershell.exe"; }

        ProcessStartInfo psi = new ProcessStartInfo();
        psi.FileName = psExe;
        psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + scriptPath + "\" " + scriptArgs;
        psi.WorkingDirectory = baseDir;
        psi.UseShellExecute = false;
        psi.CreateNoWindow = true;

        try
        {
            Process.Start(psi);
        }
        catch (Exception ex)
        {
            MessageBox.Show("启动失败：" + ex.Message, "深色/浅色切换器", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }
}
