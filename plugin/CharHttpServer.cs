using System;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace Bpsys.Plugin.Stage3D;

/// <summary>
/// 3DBP 人物查看器的本地静态文件服务（极简 HTTP/1.1，GET/HEAD only）。
/// 只监听 127.0.0.1，根目录 = &lt;PluginConfigFolder&gt;/chars。
/// 自己写 TcpListener 而不是 HttpListener：非管理员也能起，不需要 urlacl。
/// 附带好处：OBS 的“浏览器源”可以直接打开 http://127.0.0.1:端口/index.html。
/// </summary>
internal sealed class CharHttpServer : IDisposable
{
    private readonly TcpListener _listener;
    private readonly string _root;
    private readonly CancellationTokenSource _cts = new();

    public int Port { get; }
    public string RootUrl => $"http://127.0.0.1:{Port}";

    public CharHttpServer(string root, int preferredPort = 45810)
    {
        _root = Path.GetFullPath(root);
        TcpListener? ok = null;
        var port = preferredPort;
        for (; port < preferredPort + 10; port++)
        {
            try
            {
                var l = new TcpListener(IPAddress.Loopback, port);
                l.Start();
                ok = l;
                break;
            }
            catch (SocketException)
            {
                // 端口被占，顺延
            }
        }
        if (ok == null) throw new InvalidOperationException("没有可用端口");
        _listener = ok;
        Port = port;
        _ = Task.Run(AcceptLoopAsync);
    }

    private async Task AcceptLoopAsync()
    {
        while (!_cts.IsCancellationRequested)
        {
            TcpClient client;
            try { client = await _listener.AcceptTcpClientAsync(_cts.Token); }
            catch { break; }
            _ = Task.Run(() => ServeAsync(client));
        }
    }

    private async Task ServeAsync(TcpClient client)
    {
        using (client)
        {
            try
            {
                client.NoDelay = true;
                var stream = client.GetStream();
                var buf = new byte[8192];
                var sb = new StringBuilder();
                // 读到请求头结束
                while (sb.Length < 16384)
                {
                    var n = await stream.ReadAsync(buf, 0, buf.Length, _cts.Token);
                    if (n <= 0) break;
                    sb.Append(Encoding.ASCII.GetString(buf, 0, n));
                    if (sb.ToString().Contains("\r\n\r\n")) break;
                }
                var head = sb.ToString();
                var line = head.Split('\n')[0].Trim();
                var parts = line.Split(' ');
                if (parts.Length < 2) { await WriteAsync(stream, 400, "text/plain", Encoding.UTF8.GetBytes("bad")); return; }
                var method = parts[0].ToUpperInvariant();
                var urlPath = parts[1];
                var q = urlPath.IndexOf('?');
                if (q >= 0) urlPath = urlPath.Substring(0, q);
                var rel = Uri.UnescapeDataString(urlPath).TrimStart('/');
                if (rel.Length == 0) rel = "index.html";

                var full = Path.GetFullPath(Path.Combine(_root, rel.Replace('/', Path.DirectorySeparatorChar)));
                if (!full.StartsWith(_root, StringComparison.OrdinalIgnoreCase) || !File.Exists(full))
                {
                    await WriteAsync(stream, 404, "text/plain", Encoding.UTF8.GetBytes("not found: " + rel));
                    return;
                }
                var body = File.ReadAllBytes(full);
                await WriteAsync(stream, 200, ContentType(full), body, method == "HEAD");
            }
            catch
            {
                // 客户端断开/解析失败直接忽略
            }
        }
    }

    private static string ContentType(string path) => Path.GetExtension(path).ToLowerInvariant() switch
    {
        ".html" => "text/html; charset=utf-8",
        ".js" or ".mjs" => "application/javascript; charset=utf-8",
        ".css" => "text/css; charset=utf-8",
        ".json" => "application/json; charset=utf-8",
        ".gltf" => "model/gltf+json",
        ".glb" => "model/gltf-binary",
        ".bin" => "application/octet-stream",
        ".jpg" or ".jpeg" => "image/jpeg",
        ".png" => "image/png",
        ".svg" => "image/svg+xml",
        ".webp" => "image/webp",
        _ => "application/octet-stream",
    };

    private static async Task WriteAsync(NetworkStream s, int code, string type, byte[] body, bool headOnly = false)
    {
        var reason = code == 200 ? "OK" : code == 404 ? "Not Found" : "Bad Request";
        var hdr = $"HTTP/1.1 {code} {reason}\r\n" +
                  $"Content-Type: {type}\r\n" +
                  $"Content-Length: {body.Length}\r\n" +
                  $"Cache-Control: no-store\r\n" +
                  $"Connection: close\r\n\r\n";
        var hb = Encoding.ASCII.GetBytes(hdr);
        await s.WriteAsync(hb, 0, hb.Length);
        if (!headOnly) await s.WriteAsync(body, 0, body.Length);
        await s.FlushAsync();
    }

    public void Dispose()
    {
        try { _cts.Cancel(); _listener.Stop(); } catch { }
    }
}
