using System;
using System.IO;
using System.Text;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Media;
using Bpsys.Plugin.Stage3D;

namespace StageEmbedTest;

public partial class App : Application
{
    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);

        // 无交互自检：StageEmbedTest.exe --selftest notepad.exe [输出日志路径]
        int i = Array.IndexOf(e.Args, "--selftest");
        if (i >= 0 && i + 1 < e.Args.Length)
        {
            ShutdownMode = ShutdownMode.OnExplicitShutdown;
            string? outPath = i + 2 < e.Args.Length ? e.Args[i + 2] : null;
            _ = RunSelfTestAsync(e.Args[i + 1], outPath);
            return;
        }

        var win = new MainWindow();
        MainWindow = win;
        win.Show();
    }

    private async Task RunSelfTestAsync(string exe, string? outPath)
    {
        outPath ??= Path.Combine(AppContext.BaseDirectory, "selftest.log");
        var log = new StringBuilder();
        try
        {
            log.AppendLine($"exe={exe}");
            var win = new Window
            {
                Width = 880,
                Height = 560,
                Title = "3DBP embed selftest",
                Background = Brushes.Black,
                WindowStartupLocation = WindowStartupLocation.CenterScreen,
            };
            var host = new StageHost(exe, 45799, string.Empty);
            bool failed = false;
            host.EmbedFailed += reason =>
            {
                failed = true;
                log.AppendLine($"EmbedFailed={reason}");
            };
            win.Content = host;
            win.Show();
            win.UpdateLayout();

            var deadline = DateTime.UtcNow.AddSeconds(14);
            while (DateTime.UtcNow < deadline && !host.IsEmbedded && !failed)
            {
                await Task.Delay(200);
            }
            log.AppendLine($"IsEmbedded={host.IsEmbedded}");
            log.AppendLine($"ChildSize={host.ChildSize.Width}x{host.ChildSize.Height}");

            win.Width = 640;
            win.Height = 420;
            win.UpdateLayout();
            await Task.Delay(900);
            log.AppendLine($"AfterResize={host.ChildSize.Width}x{host.ChildSize.Height}");

            win.Close();
            await Task.Delay(500);
            log.AppendLine($"AliveAfterClose={host.IsEmbedded}");
        }
        catch (Exception ex)
        {
            log.AppendLine("EX=" + ex);
        }
        finally
        {
            try { File.WriteAllText(outPath, log.ToString(), Encoding.UTF8); } catch { }
            Shutdown();
        }
    }
}
