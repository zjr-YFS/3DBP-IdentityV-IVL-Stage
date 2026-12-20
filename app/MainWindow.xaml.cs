using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Media.Media3D;
using System.Windows.Threading;
using Bpsys.Plugin.Stage3D;
using ThreeDbp.Studio.Rendering;

namespace ThreeDbp.Studio;

public partial class MainWindow : Window
{
    private readonly CameraRig _rig = new();
    private readonly StageClient _client = new();
    private readonly List<CameraPreset> _cameras = new();
    private StageScene? _scene;
    private StageHost? _stageHost;
    private Point _lastMouse;
    private bool _orbiting;
    private bool _panning;
    private int _frames;
    private DateTime _fpsSince = DateTime.UtcNow;
    private string _currentGlb = "";
    private readonly DispatcherTimer _fpsTimer;

    public string LastLoadSummary { get; private set; } = "";

    public MainWindow()
    {
        InitializeComponent();

        Viewport.Camera = _rig.Camera;
        BuildLights();
        LoadCameras();

        _client.MessageReceived += OnStageMessage;

        _fpsTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(500) };
        _fpsTimer.Tick += (_, _) => UpdateFps();
        _fpsTimer.Start();
        CompositionTarget.Rendering += (_, _) => _frames++;

        StageArea.MouseLeftButtonDown += OnStageMouseDown;
        StageArea.MouseMove += OnStageMouseMove;
        StageArea.MouseLeftButtonUp += OnStageMouseUp;
        StageArea.MouseRightButtonDown += OnStageRightDown;
        StageArea.MouseRightButtonUp += OnStageRightUp;
        StageArea.MouseWheel += OnStageWheel;

        Loaded += async (_, _) =>
        {
            var glb = FindDefaultGlb();
            if (glb != null)
            {
                await LoadStageAsync(glb, "CAM_FinalWide");
            }
            else
            {
                HudState.Text = "未找到 GLB，点「载入 GLB」选择文件";
            }
        };
    }

    // ------------------------------------------------------------------ 基础设施
    private double _lightScale = 1.2;

    private void BuildLights()
    {
        double k = _lightScale;
        var g = new Model3DGroup();
        // WPF 没有 GI/曝光，用"环境光 + 三向补光"近似场馆的漫反射，强度由亮度滑块整体缩放
        g.Children.Add(new AmbientLight(Scale(0x6E, 0x78, 0x88, k)));
        g.Children.Add(new DirectionalLight(Scale(0xFF, 0xF4, 0xE8, k), new Vector3D(0.35, -1.0, -0.30)));
        g.Children.Add(new DirectionalLight(Scale(0x82, 0x9E, 0xDC, k), new Vector3D(-0.55, -0.45, 0.70)));
        g.Children.Add(new DirectionalLight(Scale(0x3A, 0x44, 0x54, k), new Vector3D(0.1, 0.85, 0.35)));
        g.Children.Add(new DirectionalLight(Scale(0x4A, 0x50, 0x5E, k), new Vector3D(0.9, -0.2, 0.3)));
        g.Children.Add(new DirectionalLight(Scale(0x4A, 0x50, 0x5E, k), new Vector3D(-0.9, -0.2, -0.3)));
        LightsVisual.Content = g;
    }

    private static Color Scale(byte r, byte g, byte b, double k) => Color.FromRgb(
        (byte)Math.Clamp(r * k, 0, 255),
        (byte)Math.Clamp(g * k, 0, 255),
        (byte)Math.Clamp(b * k, 0, 255));

    private void OnBrightnessChanged(object sender, RoutedPropertyChangedEventArgs<double> e)
    {
        _lightScale = e.NewValue;
        if (BrightnessText != null) BrightnessText.Text = $"{e.NewValue:0.0}×";
        if (LightsVisual != null) BuildLights();
    }

    private void LoadCameras()
    {
        var path = FindAsset("cameras.json");
        if (path == null)
        {
            CamCount.Text = "缺 cameras.json";
            return;
        }
        _cameras.AddRange(StageData.LoadCameras(path));
        CamList.ItemsSource = _cameras;
        CamCount.Text = _cameras.Count.ToString(CultureInfo.InvariantCulture);
    }

    private string? FindAsset(string name)
    {
        var dirs = new[]
        {
            Path.Combine(AppContext.BaseDirectory, "assets"),
            Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "..", "..", "..", "assets")),
            Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "..", "..", "..", "..", "assets")),
            Path.Combine(AppContext.BaseDirectory, "..", "..", "..", "assets"),
        };
        foreach (var d in dirs)
        {
            var p = Path.Combine(d, name);
            if (File.Exists(p)) return p;
        }
        return null;
    }

    private static string? FindDefaultGlb()
    {
        var candidates = new[]
        {
            Path.Combine(AppContext.BaseDirectory, "assets", "rfs_stage_shell.glb"),
            Path.Combine(AppContext.BaseDirectory, "assets", "rfs_arena.glb"),
            @"D:\新建文件夹 (4)\RFS_stage_3dv\scene_export_v4_tuned.glb",
        };
        return candidates.FirstOrDefault(File.Exists);
    }

    // ------------------------------------------------------------------ 载入
    public async Task<bool> LoadStageAsync(string path, string camera = "")
    {
        if (!File.Exists(path))
        {
            HudState.Text = "文件不存在：" + path;
            return false;
        }

        LoadingOverlay.Visibility = Visibility.Visible;
        LoadingText.Text = "正在解析 GLB…";
        LoadingSub.Text = Path.GetFileName(path);
        BtnLoad.IsEnabled = false;
        BtnReload.IsEnabled = false;
        await Task.Yield();

        try
        {
            var sw = System.Diagnostics.Stopwatch.StartNew();
            var scene = await Task.Run(() => new GlbLoader().Load(path));
            sw.Stop();

            _scene = scene;
            _currentGlb = path;
            // 分组已冻结，由 UI 线程组根节点，避免跨线程访问
            SceneVisual.Content = scene.AttachToNewRoot();
            GlbPathText.Text = path;

            StatTris.Text = scene.Triangles.ToString("N0");
            StatVerts.Text = scene.Vertices.ToString("N0");
            StatNodes.Text = $"{scene.NodeCount:N0} / {scene.MaterialCount}";
            StatTex.Text = $"{scene.TextureCount} 张 · {scene.TexturedMaterials}/{scene.MaterialCount} 材质";
            StatTime.Text = $"{scene.Elapsed.TotalSeconds:0.00} s";

            int lost = scene.MaterialCount - scene.TexturedMaterials;
            GlbPathText.Text = lost > 0
                ? $"{Path.GetFileName(path)}\n⚠ {lost}/{scene.MaterialCount} 个材质无贴图（需烘焙）"
                : Path.GetFileName(path);

            BuildGroupToggles(scene);

            if (camera == "frame")
            {
                _rig.FrameScene(scene.Bounds);
                HudCamera.Text = "全景";
            }
            else if (!string.IsNullOrEmpty(camera) && TryApplyCamera(camera)) { }
            else if (!TryApplyCamera("CAM_FinalWide") && _cameras.Count > 0)
                _rig.ApplyPreset(_cameras[0]);

            HudState.Text = "Media3D 预览";
            LastLoadSummary = $"tris={scene.Triangles} verts={scene.Vertices} nodes={scene.NodeCount} " +
                              $"mats={scene.MaterialCount} tex={scene.TextureCount} " +
                              $"load={scene.Elapsed.TotalSeconds:0.00}s bounds={scene.Bounds} " +
                              $"cam={_rig.Camera.Position} dir={_rig.Camera.LookDirection} " +
                              $"fov={_rig.Camera.FieldOfView:0.#} preset={_rig.CurrentPreset}";
            return true;
        }
        catch (Exception ex)
        {
            HudState.Text = "载入失败";
            LoadingText.Text = "载入失败";
            LoadingSub.Text = ex.Message;
            LastLoadSummary = "ERROR " + ex.GetType().Name + ": " + ex.Message;
            await Task.Delay(1800);
            return false;
        }
        finally
        {
            LoadingOverlay.Visibility = Visibility.Collapsed;
            BtnLoad.IsEnabled = true;
            BtnReload.IsEnabled = true;
        }
    }

    private void BuildGroupToggles(StageScene scene)
    {
        GroupPanel.Children.Clear();
        foreach (var (name, tris) in scene.GroupTriangles.OrderByDescending(kv => kv.Value))
        {
            var cb = new CheckBox
            {
                Content = $"{name}  {tris / 1000.0:0.#}k",
                IsChecked = true,
                Foreground = (Brush)FindResource("Text"),
                FontSize = 11.5,
                Margin = new Thickness(0, 0, 12, 6),
                Tag = name,
            };
            cb.Checked += (s, _) => _scene?.SetGroupVisible((string)((CheckBox)s).Tag, true);
            cb.Unchecked += (s, _) => _scene?.SetGroupVisible((string)((CheckBox)s).Tag, false);
            GroupPanel.Children.Add(cb);
        }
    }

    private bool TryApplyCamera(string name)
    {
        var preset = _cameras.FirstOrDefault(c => c.Name == name);
        if (preset == null) return false;
        _rig.ApplyPreset(preset);
        HudCamera.Text = preset.Name;
        CamList.SelectedItem = preset;
        return true;
    }

    // ------------------------------------------------------------------ 交互
    private void OnStageMouseDown(object sender, MouseButtonEventArgs e)
    {
        _orbiting = true;
        _lastMouse = e.GetPosition(StageArea);
        StageArea.CaptureMouse();
        if (_rig.IsUserControlled) HudState.Text = "自由视角";
    }

    private void OnStageMouseMove(object sender, MouseEventArgs e)
    {
        var p = e.GetPosition(StageArea);
        double dx = p.X - _lastMouse.X, dy = p.Y - _lastMouse.Y;
        if (_orbiting) _rig.Orbit(dx, dy);
        else if (_panning) _rig.Pan(dx, dy);
        if (_orbiting || _panning)
        {
            _lastMouse = p;
            if (_rig.IsUserControlled) HudState.Text = "自由视角";
        }
    }

    private void OnStageMouseUp(object sender, MouseButtonEventArgs e)
    {
        _orbiting = false;
        StageArea.ReleaseMouseCapture();
    }

    private void OnStageRightDown(object sender, MouseButtonEventArgs e)
    {
        _panning = true;
        _lastMouse = e.GetPosition(StageArea);
        StageArea.CaptureMouse();
    }

    private void OnStageRightUp(object sender, MouseButtonEventArgs e)
    {
        _panning = false;
        StageArea.ReleaseMouseCapture();
    }

    private void OnStageWheel(object sender, MouseWheelEventArgs e) => _rig.Zoom(e.Delta);

    private void OnCameraSelected(object sender, SelectionChangedEventArgs e)
    {
        if (CamList.SelectedItem is CameraPreset p)
        {
            _rig.ApplyPreset(p);
            HudCamera.Text = p.Name;
            HudState.Text = _stageHost != null ? "Godot 引擎" : "Media3D 预览";
        }
    }

    private void OnPhaseClick(object sender, RoutedEventArgs e)
    {
        if (sender is not Button { Tag: string phase }) return;
        var cam = StageData.CameraForPhase(phase);
        TryApplyCamera(cam);
        if (_client.Connected) _client.ApplyPhase(phase);
    }

    private void OnFrameScene(object sender, RoutedEventArgs e)
    {
        if (_scene == null) return;
        _rig.FrameScene(_scene.Bounds);
        HudCamera.Text = "全景";
        HudState.Text = "自由视角";
    }

    // ------------------------------------------------------------------ 载入按钮
    private async void OnLoadClick(object sender, RoutedEventArgs e)
    {
        var dlg = new Microsoft.Win32.OpenFileDialog
        {
            Filter = "glTF 二进制 (*.glb)|*.glb|所有文件 (*.*)|*.*",
            Title = "选择场馆 GLB",
        };
        if (dlg.ShowDialog(this) == true)
            await LoadStageAsync(dlg.FileName);
    }

    private async void OnReloadClick(object sender, RoutedEventArgs e)
    {
        var path = string.IsNullOrEmpty(_currentGlb) ? FindDefaultGlb() : _currentGlb;
        if (path != null) await LoadStageAsync(path, _rig.CurrentPreset);
    }

    private async void OnBrowseClick(object sender, RoutedEventArgs e)
    {
        var dlg = new Microsoft.Win32.OpenFileDialog
        {
            Filter = "glTF 二进制 (*.glb)|*.glb",
            Title = "选择场馆 GLB",
        };
        if (dlg.ShowDialog(this) == true)
            await LoadStageAsync(dlg.FileName);
    }

    // ------------------------------------------------------------------ Godot 嵌入
    private void OnEmbedClick(object sender, RoutedEventArgs e)
    {
        if (_stageHost != null)
        {
            _stageHost.KillStage();          // 先收进程，否则窗口关了舞台还在后台跑
            EmbedLayer.Children.Clear();
            _stageHost = null;
            EmbedLayer.Visibility = Visibility.Collapsed;
            EmbedStatus.Text = "已卸载，回到 Media3D 预览。";
            ModeText.Text = "Media3D 预览";
            return;
        }

        var exe = Path.Combine(AppContext.BaseDirectory, "stage", "3dbp-stage.exe");
        if (!File.Exists(exe))
        {
            EmbedStatus.Text = $"没找到 {exe}\n用 Godot 导出 Windows 程序放到该位置，或先继续用 Media3D 预览。";
            return;
        }

        var host = new StageHost(exe, 45700);
        host.EmbedFailed += reason =>
        {
            EmbedStatus.Text = "嵌入失败：" + reason;
            EmbedLayer.Visibility = Visibility.Collapsed;
            ModeText.Text = "Media3D 预览";
        };
        EmbedLayer.Children.Add(host);
        EmbedLayer.Visibility = Visibility.Visible;
        _stageHost = host;
        EmbedStatus.Text = "已启动 Godot 舞台进程，等待窗口…";
        ModeText.Text = "Godot 引擎";

        _ = ConnectIpcAsync();
    }

    private async Task ConnectIpcAsync()
    {
        if (await _client.ConnectAsync(45700, 6000))
            EmbedStatus.Text = "Godot 已连接（IPC 45700）";
        else
            EmbedStatus.Text = "舞台窗口已嵌入，但 IPC 未连上（不影响画面）";
    }

    private void OnStageMessage(System.Text.Json.JsonElement msg)
    {
        if (!msg.TryGetProperty("evt", out var evt) || evt.GetString() != "ready") return;
        if (!msg.TryGetProperty("cameras", out var cams)) return;
        var n = 0;
        foreach (var _ in cams.EnumerateArray()) n++;
        EmbedStatus.Text = $"Godot 就绪，{n} 个机位可用（IPC 45700）";
    }

    // ------------------------------------------------------------------ 快捷键
    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        switch (e.Key)
        {
            case >= Key.D1 and <= Key.D9:
                int idx = e.Key - Key.D1;
                if (idx < _cameras.Count)
                {
                    _rig.ApplyPreset(_cameras[idx]);
                    HudCamera.Text = _cameras[idx].Name;
                    HudState.Text = _stageHost != null ? "Godot 引擎" : "Media3D 预览";
                    CamList.SelectedItem = _cameras[idx];
                    CamList.ScrollIntoView(_cameras[idx]);
                }
                e.Handled = true;
                break;
            case Key.Space:
                OnFrameScene(this, new RoutedEventArgs());
                e.Handled = true;
                break;
            case Key.F11:
                ToggleFullscreen();
                e.Handled = true;
                break;
            case Key.Escape:
                if (WindowState == WindowState.Maximized) WindowState = WindowState.Normal;
                break;
            case Key.OemPlus or Key.Add:
                Brightness.Value = Math.Min(Brightness.Maximum, Brightness.Value + 0.1);
                break;
            case Key.OemMinus or Key.Subtract:
                Brightness.Value = Math.Max(Brightness.Minimum, Brightness.Value - 0.1);
                break;
        }
    }

    private void ToggleFullscreen()
        => WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized;

    // ------------------------------------------------------------------ 截图 / 帧率
    public void CaptureStage(string path)
    {
        int w = (int)Math.Max(320, StageArea.ActualWidth);
        int h = (int)Math.Max(240, StageArea.ActualHeight);
        SaveVisual(StageArea, w, h, path);
    }

    /// <summary>整窗截图（含左栏 UI），用于交付说明/回归对比。</summary>
    public void CaptureWindow(string path)
    {
        UpdateLayout();
        int w = (int)Math.Max(640, ActualWidth);
        int h = (int)Math.Max(400, ActualHeight);
        SaveVisual((Visual)Content, w, h, path);
    }

    private static void SaveVisual(Visual visual, int w, int h, string path)
    {
        var rtb = new RenderTargetBitmap(w, h, 96, 96, PixelFormats.Pbgra32);
        rtb.Render(visual);
        var enc = new PngBitmapEncoder();
        enc.Frames.Add(BitmapFrame.Create(rtb));
        using var fs = File.Create(path);
        enc.Save(fs);
    }

    private void UpdateFps()
    {
        var now = DateTime.UtcNow;
        double sec = (now - _fpsSince).TotalSeconds;
        if (sec <= 0) return;
        double fps = _frames / sec;
        _frames = 0;
        _fpsSince = now;
        HudFps.Text = $"{fps:0} fps";
    }

    // ------------------------------------------------------------------ 窗口按钮
    private void OnMinimize(object sender, RoutedEventArgs e) => WindowState = WindowState.Minimized;

    private void OnMaximize(object sender, RoutedEventArgs e) =>
        WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized;

    private void OnClose(object sender, RoutedEventArgs e) => Close();

    protected override void OnClosed(EventArgs e)
    {
        base.OnClosed(e);
        _fpsTimer.Stop();
        _stageHost?.KillStage();
        _client.Dispose();
    }
}
