using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Windows.Media.Media3D;

namespace ThreeDbp.Studio.Rendering;

/// <summary>由 Blender 导出的机位（blender/export_scene_data.py 产出）。</summary>
public sealed class CameraPreset
{
    public string Name { get; init; } = "";
    public Point3D Position { get; init; }
    public Quaternion Rotation { get; init; }
    /// <summary>引擎坐标系(Y-up)下的朝向与上方，直接来自 Blender 的世界轴。</summary>
    public Vector3D Forward { get; init; } = new(0, 0, -1);
    public Vector3D Up { get; init; } = new(0, 1, 0);
    public double FovX { get; init; } = 60;
    public double FovY { get; init; } = 40;
    public bool IsFinal { get; init; }

    public string Tag => IsFinal ? "FINAL" : "预览";
    public string FovLabel => $"{FovX:0.#}°";
}

public static class StageData
{
    public static List<CameraPreset> LoadCameras(string jsonPath)
    {
        var list = new List<CameraPreset>();
        if (!File.Exists(jsonPath)) return list;

        using var doc = JsonDocument.Parse(File.ReadAllText(jsonPath));
        if (!doc.RootElement.TryGetProperty("cameras", out var cams)) return list;

        foreach (var c in cams.EnumerateArray())
        {
            var pos = c.GetProperty("position").EnumerateArray().Select(v => v.GetDouble()).ToArray();
            var q = c.GetProperty("quaternion").EnumerateArray().Select(v => v.GetDouble()).ToArray();

            var forward = c.TryGetProperty("forward", out var f) && f.GetArrayLength() == 3
                ? Vec(f)
                : new Vector3D(0, 0, -1);
            var up = c.TryGetProperty("up", out var u) && u.GetArrayLength() == 3
                ? Vec(u)
                : new Vector3D(0, 1, 0);

            list.Add(new CameraPreset
            {
                Name = c.GetProperty("name").GetString() ?? "CAM",
                Position = new Point3D(pos[0], pos[1], pos[2]),
                // 导出的顺序是 (w, x, y, z)
                Rotation = new Quaternion(q[1], q[2], q[3], q[0]),
                Forward = forward,
                Up = up,
                FovX = c.TryGetProperty("fov_x_deg", out var fx) ? fx.GetDouble() : 60,
                FovY = c.TryGetProperty("fov_y_deg", out var fy) ? fy.GetDouble() : 40,
                IsFinal = c.TryGetProperty("is_final", out var fi) && fi.GetBoolean(),
            });
        }
        return list;
    }

    private static Vector3D Vec(System.Text.Json.JsonElement e)
    {
        var a = e.EnumerateArray().Select(v => v.GetDouble()).ToArray();
        return new Vector3D(a[0], a[1], a[2]);
    }

    /// <summary>BP 阶段 → 机位名（与 godot/scripts/stage_bridge.gd 保持一致）。</summary>
    public static string CameraForPhase(string phase) => phase switch
    {
        "pick" => "CAM_MV_PlayA",
        "ban" => "CAM_MV_AudA",
        "show" => "CAM_FinalWide",
        "result" => "CAM_AltWide",
        _ => "CAM_FinalWide",
    };
}
