// 3DBP / WPF 插件侧 —— 把 Godot 舞台进程的窗口嵌进 WPF 视觉树
// 目标框架：net10.0-windows（与 neo-bpsys-wpf 宿主一致）
//
// 原理：HwndHost 先创建一个 static 子窗口，再 Launch 舞台进程，
//       拿到它的顶层 HWND 后去掉 WS_POPUP/WS_CAPTION、加 WS_CHILD、SetParent 进来。
//       之后所有尺寸变化都走 MoveWindow（物理像素），避免 DPI 缩放错位。

using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Threading;

namespace Bpsys.Plugin.Stage3D;

public sealed class StageHost : HwndHost
{
    // ---- Win32 ----
    private const int WS_CHILD = 0x40000000;
    private const int WS_VISIBLE = 0x10000000;
    private const int WS_CLIPCHILDREN = 0x02000000;
    private const int WS_CLIPSIBLINGS = 0x04000000;
    private const int WS_POPUP = unchecked((int)0x80000000);
    private const int WS_CAPTION = 0x00C00000;
    private const int WS_THICKFRAME = 0x00040000;
    private const int WS_SYSMENU = 0x00080000;
    private const int WS_MINIMIZEBOX = 0x00020000;
    private const int WS_MAXIMIZEBOX = 0x00010000;
    private const int GWL_STYLE = -16;
    private const int WM_SIZE = 0x0005;
    private const int WM_SETFOCUS = 0x0007;
    private const uint SWP_NOACTIVATE = 0x0010;
    private const uint SWP_NOZORDER = 0x0004;
    private const uint SWP_FRAMECHANGED = 0x0020;

    [StructLayout(LayoutKind.Sequential)]
    private struct RECT { public int Left, Top, Right, Bottom; }

    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr CreateWindowEx(int dwExStyle, string lpClassName, string lpWindowName,
        int dwStyle, int x, int y, int w, int h, IntPtr hParent, IntPtr hMenu, IntPtr hInst, IntPtr lpParam);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern IntPtr SetParent(IntPtr hWndChild, IntPtr hWndNewParent);

    [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW", SetLastError = true)]
    private static extern IntPtr GetWindowLongPtr(IntPtr hWnd, int nIndex);

    [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW", SetLastError = true)]
    private static extern IntPtr SetWindowLongPtr(IntPtr hWnd, int nIndex, IntPtr dwNewLong);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool MoveWindow(IntPtr hWnd, int x, int y, int w, int h, bool repaint);

    [DllImport("user32.dll")]
    private static extern bool GetClientRect(IntPtr hWnd, out RECT r);

    [DllImport("user32.dll")]
    private static extern bool SetFocus(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool DestroyWindow(IntPtr hWnd);

    // 按进程 ID 找顶层窗口：比 Process.MainWindowHandle 可靠
    // （Win11 上 notepad 等是启动器进程，真窗口在另一个进程；Godot 建窗前 MainWindowHandle 也是 0）
    private delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);

    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(IntPtr hWnd);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetWindowTextLength(IntPtr hWnd);

    private static IntPtr FindOwnedWindow(int pid)
    {
        IntPtr titled = IntPtr.Zero;
        IntPtr anyVisible = IntPtr.Zero;
        EnumWindows((h, _) =>
        {
            GetWindowThreadProcessId(h, out uint owner);
            if (owner != (uint)pid || !IsWindowVisible(h)) return true;
            if (GetWindowTextLength(h) > 0)
            {
                titled = h;
                return false;      // 有标题的优先，直接收敛
            }
            if (anyVisible == IntPtr.Zero) anyVisible = h;
            return true;
        }, IntPtr.Zero);
        return titled != IntPtr.Zero ? titled : anyVisible;
    }

    // ---- 配置 ----
    private readonly string _stageExe;
    private readonly int _ipcPort;
    private readonly string? _args;
    private IntPtr _hostHwnd;
    private IntPtr _gameHwnd;
    private Process? _proc;
    private DispatcherTimer? _attachTimer;
    private int _attachRetry;
    private int _childW;
    private int _childH;

    /// <summary>嵌入失败（拿不到窗口）时触发，外部可退回"独立窗口"模式。</summary>
    public event Action<string>? EmbedFailed;

    public bool IsEmbedded => _gameHwnd != IntPtr.Zero;

    /// <summary>最近一次布局后子窗口的物理像素尺寸，便于自检。</summary>
    public (int Width, int Height) ChildSize => (_childW, _childH);

    /// <param name="args">
    /// null = 用 Godot 舞台的默认参数；空字符串 = 不传参数（便于用记事本等程序先验证嵌入机制）。
    /// </param>
    public StageHost(string stageExe, int ipcPort = 45700, string? args = null)
    {
        _stageExe = stageExe;
        _ipcPort = ipcPort;
        _args = args;
        // HwndHost 在窗口关闭时不一定走 DestroyWindowCore，这里兜一层防止子进程残留
        Unloaded += (_, _) => KillStage();
    }

    /// <summary>结束子进程并断开嵌入关系（幂等）。</summary>
    public void KillStage()
    {
        _attachTimer?.Stop();
        _attachTimer = null;
        _gameHwnd = IntPtr.Zero;
        if (_proc is null) return;
        try
        {
            if (!_proc.HasExited)
            {
                _proc.CloseMainWindow();
                if (!_proc.WaitForExit(1200)) _proc.Kill();
            }
        }
        catch { /* 进程已退出或无权操作 */ }
        finally
        {
            try { _proc.Dispose(); } catch { }
            _proc = null;
        }
    }

    protected override HandleRef BuildWindowCore(HandleRef hwndParent)
    {
        _hostHwnd = CreateWindowEx(0, "static", "", WS_CHILD | WS_VISIBLE | WS_CLIPCHILDREN,
            0, 0, 1, 1, hwndParent.Handle, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero);
        Launch();
        return new HandleRef(this, _hostHwnd);
    }

    protected override void DestroyWindowCore(HandleRef hwnd)
    {
        KillStage();
        if (_hostHwnd != IntPtr.Zero) { DestroyWindow(_hostHwnd); _hostHwnd = IntPtr.Zero; }
    }

    private void Launch()
    {
        // 允许只给程序名（走 PATH），便于用记事本之类先验证嵌入机制
        bool bare = Path.GetFileName(_stageExe) == _stageExe;
        if (!bare && !File.Exists(_stageExe))
        {
            EmbedFailed?.Invoke($"找不到舞台程序：{_stageExe}");
            return;
        }

        var psi = new ProcessStartInfo(_stageExe)
        {
            UseShellExecute = false,
            // 无边框 + 固定位置，嵌入前不要让它抢焦点；args 为 "" 时表示不传参数
            Arguments = _args ?? $"--position 0,0 --resolution 1920x1080 --single-window --ipc-port {_ipcPort}",
        };
        var workDir = bare ? null : Path.GetDirectoryName(_stageExe);
        if (!string.IsNullOrEmpty(workDir)) psi.WorkingDirectory = workDir;
        _proc = Process.Start(psi);
        if (_proc is null) { EmbedFailed?.Invoke("舞台进程启动失败"); return; }

        // Godot 建窗口是异步的，轮询等 HWND 出现（最多 ~10s）
        _attachRetry = 0;
        _attachTimer = new DispatcherTimer(DispatcherPriority.Background)
        { Interval = TimeSpan.FromMilliseconds(120) };
        _attachTimer.Tick += (_, _) =>
        {
            _attachRetry++;
            if (_proc.HasExited)
            {
                _attachTimer!.Stop();
                EmbedFailed?.Invoke("子进程已退出（多半是启动器进程，真正的窗口在别的进程里，无法嵌入）");
                return;
            }
            var h = _proc.MainWindowHandle;
            if (h == IntPtr.Zero || !IsWindowVisible(h)) h = FindOwnedWindow(_proc.Id);
            if (h != IntPtr.Zero)
            {
                _attachTimer!.Stop();
                Attach(h);
            }
            else if (_attachRetry > 120)
            {
                _attachTimer!.Stop();
                EmbedFailed?.Invoke("舞台窗口 14 秒内未出现（可能显卡/驱动初始化失败）");
            }
        };
        _attachTimer.Start();
    }

    private void Attach(IntPtr gameHwnd)
    {
        if (_hostHwnd == IntPtr.Zero) return;

        long style = GetWindowLongPtr(gameHwnd, GWL_STYLE).ToInt64();
        style &= ~(WS_POPUP | WS_CAPTION | WS_THICKFRAME | WS_SYSMENU | WS_MINIMIZEBOX | WS_MAXIMIZEBOX);
        style |= WS_CHILD | WS_VISIBLE | WS_CLIPCHILDREN | WS_CLIPSIBLINGS;
        SetWindowLongPtr(gameHwnd, GWL_STYLE, new IntPtr(style));

        SetParent(gameHwnd, _hostHwnd);   // 跨进程 SetParent 是允许的
        _gameHwnd = gameHwnd;
        LayoutChild();
        SetFocus(_gameHwnd);
    }

    private void LayoutChild()
    {
        if (_gameHwnd == IntPtr.Zero || _hostHwnd == IntPtr.Zero) return;
        if (!GetClientRect(_hostHwnd, out var rc)) return;
        int w = Math.Max(1, rc.Right - rc.Left);
        int h = Math.Max(1, rc.Bottom - rc.Top);
        _childW = w;
        _childH = h;
        MoveWindow(_gameHwnd, 0, 0, w, h, true);
    }

    protected override IntPtr WndProc(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        if (msg == WM_SIZE) LayoutChild();
        if (msg == WM_SETFOCUS && _gameHwnd != IntPtr.Zero) SetFocus(_gameHwnd);
        return base.WndProc(hwnd, msg, wParam, lParam, ref handled);
    }
}
