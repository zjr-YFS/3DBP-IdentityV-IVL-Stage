using System;
using System.IO;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Extensions.Hosting;
using neo_bpsys_wpf.Core.Abstractions.Services;

namespace Bpsys.Plugin.Stage3D;

/// <summary>
/// 联调/演示用：宿主启动后自动把 3DBP 舞台窗口显示出来（正常情况下也可以由用户在“前台管理”里手动打开）。
/// 结果写到 &lt;PluginConfigFolder&gt;/stage_auto.log，方便无人值守验证。
/// </summary>
internal sealed class StageAutoShow : IHostedService
{
    /// <summary>插件 XAML 窗口的运行时 Canonical ID：plugin:{PackageId}/{FrontedWindowInfo.Id}</summary>
    public const string WindowCanonicalId = "plugin:top.plfjy.bpsys.Stage3D/6F1B7E2C-9B24-4C57-90A3-2F5E1D8C4A77";

    private readonly IFrontedWindowService _windows;
    private readonly IHostApplicationLifetime _life;
    private readonly string _logPath;
    private readonly string _flagPath;

    public StageAutoShow(IFrontedWindowService windows, IHostApplicationLifetime life, string logDir)
    {
        _windows = windows;
        _life = life;
        _logPath = Path.Combine(logDir, "stage_auto.log");
        // 开关文件：<PluginConfigFolder>/stage/autoshow.flag 存在才自动显示窗口
        _flagPath = Path.Combine(logDir, "stage", "autoshow.flag");
    }

    public Task StartAsync(CancellationToken cancellationToken)
    {
        _life.ApplicationStarted.Register(() => _ = Task.Run(async () =>
        {
            try
            {
                await Task.Delay(3000, cancellationToken);
                if (!File.Exists(_flagPath))
                {
                    Log("未找到 autoshow.flag，跳过自动显示（请在“前台管理”里手动打开）");
                    return;
                }
                // WPF 窗口必须在 STA/UI 线程创建，这里切回宿主 UI 线程再调用
                var app = System.Windows.Application.Current;
                if (app == null)
                {
                    Log("Application.Current 为空，跳过自动显示");
                    return;
                }
                app.Dispatcher.Invoke(() => _windows.ShowWindow(WindowCanonicalId));
                Log($"ShowWindow OK id={WindowCanonicalId} windows={_windows.FrontedWindows.Count}");
                // 人物现在直接加载进馆内（Godot 舞台）；独立“3DBP 人物”窗口不再自动弹出，
                // 需要时仍可在“前台管理”里手动打开（或由 OBS 打开本地 45810 页面）
            }
            catch (Exception ex)
            {
                Log("ShowWindow FAILED: " + ex);
            }
        }));
        return Task.CompletedTask;
    }

    public Task StopAsync(CancellationToken cancellationToken) => Task.CompletedTask;

    private void Log(string line)
    {
        try
        {
            File.AppendAllText(_logPath, $"[{DateTime.Now:HH:mm:ss}] {line}\n", Encoding.UTF8);
        }
        catch
        {
            // 日志失败不影响主流程
        }
    }
}
