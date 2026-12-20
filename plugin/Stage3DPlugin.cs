// 3DBP / WPF 插件入口
// 目标框架：net10.0-windows，引用宿主提供的 neo-bpsys-wpf.Core.dll
//
// 说明：PluginBase 的 Initialize(HostBuilderContext, IServiceCollection) 签名已按
//       neo-bpsys-wpf.Core 的 XML 文档核对过。Info 的具体类型由 PluginSdk 定义，
//       下面留了标注 TODO 的位置，接上 SDK 后取消注释即可。

using System;
using System.Collections.Generic;
using System.IO;
using System.Threading.Tasks;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using neo_bpsys_wpf.Core.Abstractions;
using neo_bpsys_wpf.Core.Extensions.Registry;

namespace Bpsys.Plugin.Stage3D;

public sealed class Stage3DPlugin : PluginBase
{
    public override void Initialize(HostBuilderContext context, IServiceCollection services)
    {
        var pluginDir = PluginConfigFolder;   // 插件的设置/资源目录，舞台程序放在它下面
        // StageClient 是无状态的 IPC 通道，注册成单例给 UI / SmartBp 模块共用
        services.AddSingleton<StageClient>();
        services.AddSingleton(sp => new StageRuntime(sp.GetRequiredService<StageClient>(), pluginDir));
        // 前台窗口（v3 API）：插件自有 XAML 窗口，见 Stage3DWindow.cs 的说明
        services.AddFrontedWindow<Stage3DWindow, Stage3DWindowViewModel>();
        // 人物窗口（照 3DViewerIDV 思路：WebView2 + three.js 查看器 + 宿主注入选人）
        services.AddFrontedWindow<CharViewerWindow, CharViewerWindowViewModel>();
        // 联调方便：宿主启动后自动显示窗口（写入 stage_auto.log）
        // BP 选人 → Godot 舞台（馆内加载人物）
        services.AddSingleton<IHostedService>(sp => new BpBridge(
            sp.GetRequiredService<neo_bpsys_wpf.Core.Abstractions.Services.ISharedDataService>(),
            sp.GetRequiredService<StageClient>(),
            sp.GetRequiredService<IHostApplicationLifetime>()));
        services.AddSingleton<IHostedService>(sp => new StageAutoShow(
            sp.GetRequiredService<neo_bpsys_wpf.Core.Abstractions.Services.IFrontedWindowService>(),
            sp.GetRequiredService<IHostApplicationLifetime>(),
            pluginDir));
    }

    // TODO(SDK): Info 的类型由 neo-bpsys-wpf.PluginSdk 决定，接上后按下面填
    // public override PluginInfo Info => new()
    // {
    //     Id = "top.plfjy.bpsys.Stage3D",
    //     DisplayName = "3DBP 3D 电竞馆舞台",
    //     Version = "0.1.0.0",
    // };
}

/// <summary>
/// 舞台生命周期管理：找 exe → 起进程 → 嵌入 → 连 IPC → 跟随 BP 阶段切机位。
/// UI 侧只需要拿 <see cref="CreateHost"/> 得到一个可以直接放进 XAML 的控件。
/// </summary>
public sealed class StageRuntime
{
    private readonly StageClient _client;
    private StageHost? _host;

    public StageRuntime(StageClient client, string pluginDir)
    {
        _client = client;
        // 舞台程序放在插件自己的配置目录下：<插件目录>/stage/3dbp-stage.exe
        PluginDir = pluginDir;
        StageExePath = Path.Combine(PluginDir, "stage", "3dbp-stage.exe");
        _client.MessageReceived += OnStageMessage;
    }

    public string PluginDir { get; }
    public string StageExePath { get; }
    public StageClient Client => _client;
    public bool IsReady => _client.Connected;

    public IReadOnlyList<string> Cameras { get; private set; } = Array.Empty<string>();

    /// <summary>创建一个可嵌入 WPF 的舞台控件（HwndHost 子类）。</summary>
    public StageHost CreateHost(int ipcPort = 45700)
    {
        _host = new StageHost(StageExePath, ipcPort);
        _host.EmbedFailed += reason =>
        {
            // 退化路径：拿不到窗口就让用户看到独立窗口，功能不断
            System.Windows.MessageBox.Show(
                $"3D 舞台未能嵌入：{reason}\n\n舞台会在独立窗口中运行。",
                "3DBP", System.Windows.MessageBoxButton.OK, System.Windows.MessageBoxImage.Warning);
        };
        _ = ConnectAsync(ipcPort);
        return _host;
    }

    private async Task ConnectAsync(int port)
    {
        if (await _client.ConnectAsync(port))
        {
            _client.Ping();
        }
    }

    private void OnStageMessage(System.Text.Json.JsonElement msg)
    {
        if (!msg.TryGetProperty("evt", out var evt)) return;
        if (evt.GetString() == "ready" && msg.TryGetProperty("cameras", out var cams))
        {
            var list = new List<string>();
            foreach (var c in cams.EnumerateArray())
            {
                var name = c.GetString();
                if (name is not null) list.Add(name);
            }
            Cameras = list;
            _client.RememberCameras(list);
        }
    }

    /// <summary>BP 状态变化时调用（在宿主的事件回调里接一行即可）。</summary>
    public void OnBpPhaseChanged(string phase)
    {
        if (!IsReady) return;
        _client.ApplyPhase(phase);
    }

    public void Shutdown()
    {
        if (IsReady) _client.Quit();
        _client.Dispose();
    }
}
