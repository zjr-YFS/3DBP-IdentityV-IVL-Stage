using System;
using System.Windows.Media.Media3D;

namespace ThreeDbp.Studio.Rendering;

/// <summary>相机：机位预设 + 鼠标轨道控制（左键旋转 / 滚轮推拉 / 右键平移）。</summary>
public sealed class CameraRig
{
    public PerspectiveCamera Camera { get; } = new()
    {
        NearPlaneDistance = 0.05,
        FarPlaneDistance = 2000,
    };

    private Point3D _target;
    private double _yaw;
    private double _pitch;
    private double _dist = 60;
    private bool _hasTarget;

    public string CurrentPreset { get; private set; } = "";
    public bool IsUserControlled { get; private set; }

    public void ApplyPreset(CameraPreset p)
    {
        CurrentPreset = p.Name;
        IsUserControlled = false;

        Camera.Position = p.Position;
        // 直接用导出的 forward/up，不还原四元数（坐标系共轭极易出错）
        var fwd = p.Forward;
        if (fwd.LengthSquared < 1e-9) fwd = new Vector3D(0, 0, -1);
        fwd.Normalize();
        var up = p.Up;
        if (up.LengthSquared < 1e-9) up = new Vector3D(0, 1, 0);
        up.Normalize();

        Camera.LookDirection = fwd;
        Camera.UpDirection = up;
        Camera.FieldOfView = p.FovX;

        SyncOrbitFromCamera(p.Position + fwd * _dist);
        _hasTarget = true;
    }

    /// <summary>由当前位置/朝向反推轨道参数，让鼠标能无缝接管。</summary>
    private void SyncOrbitFromCamera(Point3D target)
    {
        var dir = Camera.LookDirection;
        if (dir.LengthSquared < 1e-9) dir = new Vector3D(0, 0, -1);
        dir.Normalize();

        _target = target;
        var off = Camera.Position - _target;
        var len = off.Length;
        if (len < 1e-6) { off = -dir; len = 1; }
        _dist = len;
        _pitch = Math.Asin(Math.Clamp(off.Y / len, -1, 1));
        _yaw = Math.Atan2(off.X, off.Z);
    }

    private void UpdateFromOrbit()
    {
        double cp = Math.Cos(_pitch), sp = Math.Sin(_pitch);
        var off = new Vector3D(_dist * cp * Math.Sin(_yaw), _dist * sp, _dist * cp * Math.Cos(_yaw));
        Camera.Position = _target + off;
        Camera.LookDirection = -off;
        Camera.UpDirection = new Vector3D(0, 1, 0);
    }

    public void Orbit(double dx, double dy)
    {
        if (!_hasTarget) return;
        IsUserControlled = true;
        _yaw -= dx * 0.006;
        _pitch = Math.Clamp(_pitch + dy * 0.005, -1.45, 1.45);
        UpdateFromOrbit();
    }

    public void Zoom(double delta)
    {
        if (!_hasTarget) return;
        IsUserControlled = true;
        _dist = Math.Clamp(_dist * (delta > 0 ? 1.12 : 0.89), 1.2, 400);
        UpdateFromOrbit();
    }

    public void Pan(double dx, double dy)
    {
        if (!_hasTarget) return;
        IsUserControlled = true;
        var forward = Camera.LookDirection;
        forward.Normalize();
        var right = Vector3D.CrossProduct(forward, new Vector3D(0, 1, 0));
        if (right.LengthSquared < 1e-9) right = new Vector3D(1, 0, 0);
        right.Normalize();
        var up = Vector3D.CrossProduct(right, forward);
        up.Normalize();

        double scale = _dist * 0.0016;
        _target += right * (-dx * scale) + up * (dy * scale);
        UpdateFromOrbit();
    }

    /// <summary>把相机拉到整个场景外，用于"全景"按钮。</summary>
    public void FrameScene(Rect3D bounds)
    {
        if (bounds.IsEmpty) return;
        var c = new Point3D(bounds.X + bounds.SizeX / 2, bounds.Y + bounds.SizeY / 2, bounds.Z + bounds.SizeZ / 2);
        double radius = Math.Max(Math.Max(bounds.SizeX, bounds.SizeY), bounds.SizeZ) * 0.5;
        _dist = Math.Max(radius * 2.6, 8);
        _target = c;
        _yaw = Math.PI * 0.15;
        _pitch = 0.35;
        _hasTarget = true;
        IsUserControlled = true;
        CurrentPreset = "";
        UpdateFromOrbit();
    }
}
