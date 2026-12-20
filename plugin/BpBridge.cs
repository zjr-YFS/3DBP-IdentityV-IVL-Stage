using System;
using System.Collections.Generic;
using System.IO;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Extensions.Hosting;
using neo_bpsys_wpf.Core.Abstractions.Services;

namespace Bpsys.Plugin.Stage3D;

/// <summary>
/// 把宿主的 BP 选人状态同步给 Godot 舞台（IPC：{"cmd":"picks"}）：
/// 读 ISharedDataService.CurrentGame —— HunPlayer.Character.Name 与 SurPlayerList[].Character.Name，
/// 700ms 比对一次，变了才推（没选人时不推，避免把舞台清空）。
/// </summary>
internal sealed class BpBridge : IHostedService
{
    private readonly ISharedDataService _shared;
    private readonly StageClient _client;
    private readonly IHostApplicationLifetime _life;
    private readonly string _modelRoot;
    private string _last = "";
    private int _lastSession = -1;
    private CancellationTokenSource? _cts;

    public BpBridge(ISharedDataService shared, StageClient client, IHostApplicationLifetime life)
    {
        _shared = shared;
        _client = client;
        _life = life;
        _modelRoot = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
            "neo-bpsys-wpf", "Plugins", "3DViewerIDV", "wwwroot");
    }

    public Task StartAsync(CancellationToken cancellationToken)
    {
        _cts = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        _life.ApplicationStarted.Register(() => _ = Task.Run(LoopAsync));
        return Task.CompletedTask;
    }

    private async Task LoopAsync()
    {
        var token = _cts?.Token ?? CancellationToken.None;
        while (!token.IsCancellationRequested)
        {
            try
            {
                if (_client.Connected)
                {
                    // 重新连上舞台（舞台晚启动 / 重启过）：缓存作废，把当前选人重新推一遍
                    var session = _client.Session;
                    if (session != _lastSession)
                    {
                        _lastSession = session;
                        _last = "";
                    }
                    var hunter = "";
                    var survivors = new List<string>();
                    try
                    {
                        var g = _shared.CurrentGame;
                        if (g != null)
                        {
                            hunter = g.HunPlayer?.Character?.Name ?? "";
                            if (g.SurPlayerList != null)
                            {
                                foreach (var p in g.SurPlayerList)
                                {
                                    survivors.Add(p?.Character?.Name ?? "");
                                }
                            }
                        }
                    }
                    catch
                    {
                        // 读跨线程模型失败就当本轮没数据
                    }
                    while (survivors.Count < 4) survivors.Add("");
                    var hasAny = hunter.Length > 0 || survivors.Exists(x => x.Length > 0);
                    var json = JsonSerializer.Serialize(new { hunter, survivors });
                    if (hasAny && json != _last)
                    {
                        _last = json;
                        _client.SetPicks(hunter, survivors, _modelRoot);
                    }
                }
            }
            catch
            {
                // 忽略单轮异常
            }
            try { await Task.Delay(700, token); }
            catch { break; }
        }
    }

    public Task StopAsync(CancellationToken cancellationToken) => Task.CompletedTask;
}
