using System;
using System.IO;
using System.Text;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Media.Imaging;

namespace ThreeDbp.Studio;

public partial class App : Application
{
    protected override async void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);

        var win = new MainWindow();
        MainWindow = win;
        win.Show();

        // 无人值守截图：ThreeDbpStudio.exe --shot|--shotui <glb> <out.png> [机位名]
        if (e.Args.Length >= 3 && (e.Args[0] == "--shot" || e.Args[0] == "--shotui"))
        {
            bool wholeWindow = e.Args[0] == "--shotui";
            string glb = e.Args[1], png = e.Args[2];
            string camera = e.Args.Length >= 4 ? e.Args[3] : "";

            bool ok = await win.LoadStageAsync(glb, camera).ConfigureAwait(true);
            await Task.Delay(900);
            try
            {
                if (wholeWindow) win.CaptureWindow(png);
                else win.CaptureStage(png);
                File.AppendAllText(png + ".log",
                    $"ok={ok} loaded={win.LastLoadSummary}\n", Encoding.UTF8);
            }
            catch (Exception ex)
            {
                File.AppendAllText(png + ".log", "EX=" + ex + "\n", Encoding.UTF8);
            }
            Shutdown();
        }
    }
}
