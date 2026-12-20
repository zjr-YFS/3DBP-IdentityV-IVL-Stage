using System;
using System.IO;
using System.Text.Json;
using System.Windows;
using Bpsys.Plugin.Stage3D;

namespace StageEmbedTest;

public partial class MainWindow : Window
{
    private StageHost? _host;
    private readonly StageClient _client = new();

    public MainWindow()
    {
        InitializeComponent();
        ExePath.Text = Path.Combine(AppContext.BaseDirectory, "stage", "3dbp-stage.exe");
        _client.MessageReceived += OnStageMessage;
        Closed += (_, _) =>
        {
            DetachStage();
            _client.Dispose();
        };
    }

    private void OnStageMessage(JsonElement msg)
    {
        if (!msg.TryGetProperty("evt", out var evt)) return;
        if (evt.GetString() != "ready") return;
        if (!msg.TryGetProperty("cameras", out var cams)) return;

        Cameras.Items.Clear();
        foreach (var c in cams.EnumerateArray())
        {
            var name = c.GetString();
            if (name is not null) Cameras.Items.Add(name);
        }
        if (Cameras.Items.Count > 0) Cameras.SelectedIndex = 0;
        Status.Text = $"IPC 已就绪，{Cameras.Items.Count} 个机位";
    }

    private void OnEmbed(object sender, RoutedEventArgs e)
        => Embed(ExePath.Text.Trim(), NoArgs.IsChecked == true ? string.Empty : null);

    private void OnNotepad(object sender, RoutedEventArgs e)
    {
        var path = Path.Combine(Environment.SystemDirectory, "notepad.exe");
        ExePath.Text = path;
        NoArgs.IsChecked = true;
        Embed(path, string.Empty);
    }

    private void Embed(string exe, string? args)
    {
        DetachStage();
        if (string.IsNullOrWhiteSpace(exe))
        {
            Status.Text = "请先填可执行文件路径";
            return;
        }
        _host = new StageHost(exe, 45700, args);
        _host.EmbedFailed += reason =>
            Status.Text = $"嵌入失败：{reason}\n（可以先用「记事本」按钮确认机制是否可用）";
        StageContainer.Children.Add(_host);
        Status.Text = "已启动，等待窗口出现…";
    }

    private void OnDetach(object sender, RoutedEventArgs e) => DetachStage();

    private void DetachStage()
    {
        if (_host is null) return;
        StageContainer.Children.Remove(_host);
        _host = null;
        Status.Text = "已卸载";
    }

    private async void OnConnect(object sender, RoutedEventArgs e)
    {
        Status.Text = "连接中…";
        var ok = await _client.ConnectAsync(45700, 4000);
        Status.Text = ok ? "IPC 已连接" : "连不上 127.0.0.1:45700（舞台没起来？）";
        if (ok) _client.Ping();
    }

    private void OnCamera(object sender, RoutedEventArgs e)
    {
        if (Cameras.SelectedItem is not string preset)
        {
            Status.Text = "先连接 IPC 并选择机位";
            return;
        }
        _client.SetCamera(preset, Instant.IsChecked == true);
        Status.Text = $"已请求切到 {preset}";
    }
}
