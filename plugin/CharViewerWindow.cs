using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Media;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;
using neo_bpsys_wpf.Core.Abstractions;
using neo_bpsys_wpf.Core.Abstractions.Services;
using neo_bpsys_wpf.Core.Attributes;
using neo_bpsys_wpf.Core.Controls;

namespace Bpsys.Plugin.Stage3D;

/// <summary>
/// 3DBP 人物窗口（照 3DViewerIDV 的思路：WebView2 + three.js 本地查看器 + 宿主注入选人数据）。
///
/// 与 3D 舞台窗口（Stage3DWindow）一样继承 FrontedWindowBase，并且：
///   - AllowsTransparency = false（分层窗口不能承载 WebView2 的 HWND）
///   - 重写 OnContentChanged 跳过基类的 Viewbox 包裹（否则 Viewbox 缩放会让 WebView2 白屏）
/// </summary>
[FrontedWindowInfo("C4E1A9D2-7B3F-4C62-9E1A-5D8B2F6C3A90", "3DBP 人物")]
public sealed class CharViewerWindow : FrontedWindowBase
{
    /// <summary>插件 XAML 窗口的运行时 Canonical ID</summary>
    public const string CanonicalId = "plugin:top.plfjy.bpsys.Stage3D/C4E1A9D2-7B3F-4C62-9E1A-5D8B2F6C3A90";

    private readonly StageRuntime _runtime;
    private readonly ISharedDataService _shared;
    private readonly WebView2 _web = new WebView2();
    private readonly DispatcherTimer _timer;
    private string _lastPayload = "";
    private bool _pageReady;
    private bool _initialized;
    private int _navTries;
    private CharHttpServer? _server;
    private string _baseUrl = "";

    public CharViewerWindow(StageRuntime runtime, ISharedDataService shared)
    {
        _runtime = runtime;
        _shared = shared;

        Title = "3DBP 人物";
        Width = 1100;
        Height = 680;
        AllowsTransparency = false;
        Background = new SolidColorBrush(Color.FromRgb(0x0B, 0x10, 0x1C));

        Content = _web;
        Loaded += OnLoaded;

        // 选人变化没有探到细粒度事件时也能刷新（每 700ms 比一次 JSON，变才推）
        _timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(700) };
        _timer.Tick += async (_, _) => await PushIfChangedAsync();
        _timer.Start();
    }

    /// <summary>刻意跳过 base：FrontedWindowBase 会把 Content 包进 Viewbox，WebView2(HWND) 会白屏。</summary>
    protected override void OnContentChanged(object oldContent, object newContent)
    {
    }

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        if (_initialized) return;
        _initialized = true;
        try
        {
            var charsDir = Path.Combine(_runtime.PluginDir, "chars");
            var userData = Path.Combine(_runtime.PluginDir, "WebView2");
            Directory.CreateDirectory(userData);

            // 本机 WebView2 的 renderer 沙箱起不来（一导航就 RenderProcessExited Crashed）；
            // 页面全是本地文件，加 --no-sandbox 可正常渲染（实测）
            var options = new CoreWebView2EnvironmentOptions("--no-sandbox");
            var env = await CoreWebView2Environment.CreateAsync(null, userData, options);
            await _web.EnsureCoreWebView2Async(env);
            var core = _web.CoreWebView2;

            // 本地静态服务（自己写的 TcpListener，见 CharHttpServer.cs）：
            // 页面、three.js、87 个角色模型全部同源，不用虚拟站点（虚拟站点不穿透 junction）
            _server = new CharHttpServer(charsDir);
            Log("char server -> " + _server.RootUrl);

            core.NavigationStarting += (_, args) => Log("nav starting: " + args.Uri);
            core.ProcessFailed += (_, args) => Log("process failed: " + args.ProcessFailedKind);
            core.NavigationCompleted += async (_, args) =>
            {
                Log($"nav completed success={args.IsSuccess} webError={args.WebErrorStatus}");
                if (args.IsSuccess)
                {
                    _pageReady = true;
                    await PushIfChangedAsync(force: true);
                    return;
                }
                if (_navTries++ < 3)
                {
                    await Task.Delay(900);
                    var url = $"{_baseUrl}/index.html?r={_navTries}";
                    Log("retry navigate -> " + url);
                    core.Navigate(url);
                }
            };
            _baseUrl = _server.RootUrl;
            core.Navigate(_baseUrl + "/index.html");
            Log($"navigate -> {_baseUrl}/index.html charsDir={charsDir}");
        }
        catch (Exception ex)
        {
            Log("init failed: " + ex);
        }
    }

    /// <summary>从宿主 BP 数据里取“当前已选角色”：Game.HunPlayer.Character / SurPlayerList[].Character。</summary>
    private string BuildPayload()
    {
        try
        {
            var game = _shared.CurrentGame;
            if (game == null) return "";
            var hunter = game.HunPlayer?.Character?.Name;
            var survivors = new List<string>();
            if (game.SurPlayerList != null)
            {
                foreach (var p in game.SurPlayerList)
                {
                    survivors.Add(p?.Character?.Name ?? "");
                }
            }
            while (survivors.Count < 4) survivors.Add("");
            var hasAny = !string.IsNullOrEmpty(hunter) || survivors.Any(s => !string.IsNullOrEmpty(s));
            if (!hasAny) return "";
            return JsonSerializer.Serialize(new
            {
                hunter = hunter ?? "",
                survivors = survivors.Take(4).ToArray(),
            });
        }
        catch (Exception ex)
        {
            Log("build payload failed: " + ex.Message);
            return "";
        }
    }

    private async Task PushIfChangedAsync(bool force = false)
    {
        if (!_pageReady || _web.CoreWebView2 == null) return;
        var json = BuildPayload();
        if (string.IsNullOrEmpty(json)) return;
        if (!force && json == _lastPayload) return;
        _lastPayload = json;
        try
        {
            await _web.CoreWebView2.ExecuteScriptAsync($"window.set3dbpPicks && set3dbpPicks({json})");
            Log("pushed " + json);
        }
        catch (Exception ex)
        {
            Log("push failed: " + ex.Message);
        }
    }

    private void Log(string line)
    {
        try
        {
            File.AppendAllText(Path.Combine(_runtime.PluginDir, "charviewer.log"),
                $"[{DateTime.Now:HH:mm:ss}] {line}\n", Encoding.UTF8);
        }
        catch
        {
            // 日志失败不影响主流程
        }
    }
}

/// <summary>窗口的 DataContext 占位。</summary>
public sealed class CharViewerWindowViewModel : ViewModelBase
{
}
