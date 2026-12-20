using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using neo_bpsys_wpf.Core.Abstractions;
using neo_bpsys_wpf.Core.Attributes;
using neo_bpsys_wpf.Core.Controls;

namespace Bpsys.Plugin.Stage3D;

/// <summary>
/// 3DBP 舞台窗口（插件自有 XAML 窗口 · v3 API：services.AddFrontedWindow&lt;TView, TViewModel&gt;()）。
///
/// 为什么是这个形态，而不是把控件塞进内置 BP 窗口（已实测，见 docs/技术方案.md §11）：
///   1. 旧“把 WPF 控件注入内置前台窗口”的 API 在 v3 已被移除，只能注册成
///      FrontedV3Control（Designer 可摆放控件）进 v3 布局窗口；
///   2. 内置 8 个布局窗口的 AllowsTransparency 全是 true（分层窗口），
///      分层窗口里的子 HWND 不会显示（实测：不透明窗口 green=46%，透明窗口 green=0%）；
///   3. 本窗口是插件自己的 FrontedWindowBase，可以把 AllowsTransparency 显式设为 false，
///      HwndHost 里的 Godot 窗口才能被真正合成进画面。
/// </summary>
[FrontedWindowInfo("6F1B7E2C-9B24-4C57-90A3-2F5E1D8C4A77", "3DBP 舞台")]
public sealed class Stage3DWindow : FrontedWindowBase
{
    private readonly StageHost _host;

    public Stage3DWindow(StageRuntime runtime)
    {
        Title = "3DBP 舞台";
        Width = 1280;
        Height = 720;

        // 必须是 false：分层窗口不能承载子 HWND（Godot 窗口会完全不可见）
        AllowsTransparency = false;
        Background = Brushes.Black;

        _host = runtime.CreateHost();
        var root = new Grid { ClipToBounds = true };
        root.Children.Add(_host);
        Content = root;
    }

    /// <summary>
    /// 刻意不调用 base。
    /// FrontedWindowBase.OnContentChanged 会把 Content 包进一个自动缩放的 Viewbox；
    /// Viewbox 的渲染变换对子 HWND 无效（HWND 不参与 WPF 的绘制变换），
    /// 结果就是 WebView2 / Godot 子窗口变白或消失。
    /// Content 依赖属性自己会处理逻辑树父子关系，跳过 base 是安全的——
    /// 官方第三方 3DViewerIDV 插件对 WebView2 用的就是同一手法。
    /// </summary>
    protected override void OnContentChanged(object oldContent, object newContent)
    {
    }
}

/// <summary>窗口的 DataContext 占位。窗口内容纯代码构建，不依赖绑定。</summary>
public sealed class Stage3DWindowViewModel : ViewModelBase
{
}
