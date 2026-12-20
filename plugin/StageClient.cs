// 3DBP / WPF 插件侧 —— 与 Godot 舞台进程的 IPC 客户端
// 协议：127.0.0.1:45700 上的 TCP，一行一条 JSON，双向。
//   → {"cmd":"camera","preset":"CAM_FinalWide","instant":false}
//   → {"cmd":"tint","a":"ff2b3d","b":"2bb8ff"}
//   ← {"evt":"ready","cameras":["CAM_FinalWide", ...]}
//
// 连接策略（v18）：
//   宿主和 stage 进程并行启动，冷启动（重启电脑后首次）Godot 加载 135MB 场景可能要 10s+，
//   早期只重试 8 秒且断了不重连，结果通道永久断开 → BP 的选人推不到舞台 → 馆里没有 3D 人物。
//   现在：首次等待 8 秒，没赶上就由后台连接线程一直重试；读循环退出（舞台重启/退出）后同样自动重连。
//   每次成功连接 Session 自增，BpBridge 据此在重连后重新下发当前选人。

using System;
using System.Collections.Generic;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;

namespace Bpsys.Plugin.Stage3D;

public sealed class StageClient : IDisposable
{
    private readonly object _gate = new();
    private TcpClient? _tcp;
    private NetworkStream? _stream;
    private Thread? _reader;
    private Thread? _connector;
    private volatile bool _running;
    private volatile bool _disposed;
    private int _session;

    public event Action<JsonElement>? MessageReceived;
    public event Action? Disconnected;

    public bool Connected => _running && !_disposed && _tcp is { Connected: true };
    public int Port { get; private set; }

    /// <summary>每次（重新）连上舞台 +1；重连后据此重新下发 BP 选人等状态。</summary>
    public int Session => Volatile.Read(ref _session);

    /// <summary>宿主可以和舞台进程并行启动：先带重试连 8 秒；没赶上也会在后台一直重试，直到舞台就绪或 Dispose。</summary>
    public async Task<bool> ConnectAsync(int port, int timeoutMs = 8000, CancellationToken ct = default)
    {
        Port = port;
        var ok = await TryConnectAsync(port, timeoutMs, ct);
        if (!ok) StartConnector(port);
        return ok;
    }

    private async Task<bool> TryConnectAsync(int port, int timeoutMs, CancellationToken ct)
    {
        var deadline = Environment.TickCount64 + timeoutMs;
        while (Environment.TickCount64 < deadline && !ct.IsCancellationRequested && !_disposed)
        {
            try
            {
                var tcp = new TcpClient { NoDelay = true };
                await tcp.ConnectAsync("127.0.0.1", port, ct);
                Attach(tcp);
                return true;
            }
            catch (SocketException)
            {
                await Task.Delay(150, ct);
            }
            catch (OperationCanceledException)
            {
                return false;
            }
        }
        return false;
    }

    private void Attach(TcpClient tcp)
    {
        lock (_gate)
        {
            if (_disposed)
            {
                try { tcp.Dispose(); } catch { }
                return;
            }
            _tcp = tcp;
            _stream = tcp.GetStream();
            _running = true;
            Interlocked.Increment(ref _session);
            _reader = new Thread(ReadLoop) { IsBackground = true, Name = "3dbp-stage-ipc" };
            _reader.Start();
        }
    }

    private void StartConnector(int port)
    {
        lock (_gate)
        {
            if (_disposed || port <= 0) return;
            if (_connector is { IsAlive: true }) return;
            _connector = new Thread(() => ConnectorLoop(port)) { IsBackground = true, Name = "3dbp-stage-reconnect" };
            _connector.Start();
        }
    }

    /// <summary>后台重连：舞台进程晚于宿主监听、或中途重启，都能自己连回来。</summary>
    private void ConnectorLoop(int port)
    {
        while (!_disposed)
        {
            TcpClient? tcp = null;
            try
            {
                tcp = new TcpClient { NoDelay = true };
                var ar = tcp.BeginConnect("127.0.0.1", port, null, null);
                var ok = ar.AsyncWaitHandle.WaitOne(800);
                if (ok) tcp.EndConnect(ar);
                ar.AsyncWaitHandle.Close();
                if (ok && tcp.Connected)
                {
                    Attach(tcp);
                    return;
                }
            }
            catch
            {
                // 舞台还没起来：等下一轮
            }
            finally
            {
                try { tcp?.Dispose(); } catch { }
            }
            try { Thread.Sleep(900); } catch { return; }
        }
    }

    private void ReadLoop()
    {
        var buffer = new byte[8192];
        var sb = new StringBuilder();
        try
        {
            while (_running)
            {
                var stream = _stream;
                if (stream is null) break;
                int n = stream.Read(buffer, 0, buffer.Length);
                if (n <= 0) break;
                sb.Append(Encoding.UTF8.GetString(buffer, 0, n));
                while (true)
                {
                    var text = sb.ToString();
                    int nl = text.IndexOf('\n');
                    if (nl < 0) break;
                    var line = text[..nl].Trim();
                    sb.Remove(0, nl + 1);
                    if (line.Length == 0) continue;
                    try
                    {
                        using var doc = JsonDocument.Parse(line);
                        var payload = doc.RootElement.Clone();
                        if (MessageReceived is not null)
                        {
                            foreach (var h in MessageReceived.GetInvocationList())
                            {
                                try { ((Action<JsonElement>)h)(payload); } catch { /* 单个订阅者异常不影响通道 */ }
                            }
                        }
                    }
                    catch (JsonException) { /* 半包/坏包丢弃 */ }
                }
            }
        }
        catch (Exception) { /* 进程退出 / 连接关闭 */ }
        finally
        {
            _running = false;
            TcpClient? old;
            lock (_gate)
            {
                old = _tcp;
                _tcp = null;
                _stream = null;
            }
            try { old?.Dispose(); } catch { }
            try { Disconnected?.Invoke(); } catch { }
            // 舞台进程比宿主晚就绪、或中途重启：自动重连（新连接 Session+1，触发重发选人）
            if (!_disposed && Port > 0) StartConnector(Port);
        }
    }

    private void Send(object payload)
    {
        var json = JsonSerializer.Serialize(payload) + "\n";
        var bytes = Encoding.UTF8.GetBytes(json);
        lock (_gate)
        {
            var s = _stream;
            if (s is null) return;
            try
            {
                s.Write(bytes, 0, bytes.Length);
                s.Flush();
            }
            catch
            {
                // 写失败：关掉 socket 让读循环退出并触发重连
                _running = false;
                try { _tcp?.Close(); } catch { }
            }
        }
    }

    // ---- 便捷方法：把 BP 状态翻译成舞台动作 ----
    public void SetCamera(string preset, bool instant = false)
        => Send(new { cmd = "camera", preset, instant });

    public void SetTeamTint(string hexA, string hexB)
        => Send(new { cmd = "tint", a = hexA, b = hexB });

    public void SetExposureScale(float scale)
        => Send(new { cmd = "exposure", scale });

    public void SetFogDensity(float density)
        => Send(new { cmd = "fog", density });

    public void Ping() => Send(new { cmd = "ping" });
    public void Quit() => Send(new { cmd = "quit" });

    /// <summary>BP 选人：把当前已选角色推给 Godot 舞台（在馆内加载人物模型）。</summary>
    public void SetPicks(string hunter, IReadOnlyList<string> survivors, string modelRoot)
        => Send(new { cmd = "picks", hunter, survivors, model_root = modelRoot });

    /// <summary>按 BP 阶段选机位：选人用近景、BAN 用摇臂、结算用全景。</summary>
    public void ApplyPhase(string phase, bool instant = false)
    {
        var preset = phase switch
        {
            "pick" => "CAM_MV_PlayA",
            "ban" => "CAM_MV_AudA",
            "show" => "CAM_FinalWide",
            "result" => "CAM_AltWide",
            _ => "CAM_FinalWide",
        };
        SetCamera(preset, instant);
    }

    public IReadOnlyList<string> KnownCameras { get; private set; } = Array.Empty<string>();

    internal void RememberCameras(IEnumerable<string> names)
        => KnownCameras = new List<string>(names);

    public void Dispose()
    {
        _disposed = true;
        _running = false;
        lock (_gate)
        {
            try { _stream?.Dispose(); } catch { }
            try { _tcp?.Dispose(); } catch { }
            _stream = null;
            _tcp = null;
        }
    }
}
