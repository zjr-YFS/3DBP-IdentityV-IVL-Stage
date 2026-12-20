using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Media.Media3D;

namespace ThreeDbp.Studio.Rendering;

/// <summary>载入后的场馆：按"分组 × 材质"合并成若干 MeshGeometry3D，减少 draw call。</summary>
public sealed class StageScene
{
    private Model3DGroup _root = new();

    /// <summary>UI 线程持有的根节点（各分组已冻结，可安全跨线程传递）。</summary>
    public Model3DGroup Root => _root;
    public Dictionary<string, Model3DGroup> Groups { get; } = new();
    public Dictionary<string, int> GroupTriangles { get; } = new();

    public int Triangles { get; internal set; }
    public int Vertices { get; internal set; }
    public int NodeCount { get; internal set; }
    public int MaterialCount { get; internal set; }
    public int TextureCount { get; internal set; }
    /// <summary>真正带基础色贴图的材质数（其余是纯色，glTF 里本来就丢了程序化贴图）。</summary>
    public int TexturedMaterials { get; internal set; }
    public TimeSpan Elapsed { get; internal set; }
    public Rect3D Bounds { get; internal set; }
    public string SourcePath { get; internal set; } = "";

    /// <summary>必须由 UI 线程调用：把已冻结的分组挂到一个 UI 线程创建的根节点下。</summary>
    public Model3DGroup AttachToNewRoot()
    {
        var root = new Model3DGroup();
        foreach (var g in Groups.Values) root.Children.Add(g);
        _root = root;
        return root;
    }

    public void SetGroupVisible(string group, bool visible)
    {
        if (!Groups.TryGetValue(group, out var g)) return;
        if (_root.Children.Contains(g)) _root.Children.Remove(g);
        if (visible) _root.Children.Add(g);
    }
}

/// <summary>glTF 2.0 / GLB 载入器（纯 WPF，无第三方依赖）。</summary>
public sealed class GlbLoader
{
    private readonly Dictionary<int, BitmapSource> _imageCache = new();
    private readonly Dictionary<int, Material> _materialCache = new();
    private byte[] _bin = Array.Empty<byte>();
    private JsonDocument? _doc;
    private readonly Dictionary<(string Group, int Mat), Builder> _builders = new();
    private readonly GeometryMeshCounts _counts = new();
    private int _texturedMaterials;

    /// <summary>预览用的"抬黑位"：极低亮度的均匀自发光，避免烘焙后的暗部彻底看不见。</summary>
    private static readonly Brush AmbientLift = CreateLift();

    private static Brush CreateLift()
    {
        var b = new SolidColorBrush(Color.FromRgb(0x11, 0x14, 0x18));
        b.Freeze();
        return b;
    }

    public StageScene Load(string path)
    {
        SourcePathOfCurrentFile = path;
        var sw = Stopwatch.StartNew();
        var scene = new StageScene { SourcePath = path };

        using (var fs = File.OpenRead(path))
        using (var br = new BinaryReader(fs))
        {
            if (br.ReadUInt32() != 0x46546C67) throw new InvalidDataException("不是 GLB 文件");
            br.ReadUInt32();
            br.ReadUInt32();

            JsonDocument? doc = null;
            while (fs.Position < fs.Length)
            {
                uint len = br.ReadUInt32();
                uint type = br.ReadUInt32();
                var data = br.ReadBytes((int)len);
                if (type == 0x4E4F534A) doc = JsonDocument.Parse(data);
                else if (type == 0x004E4942) _bin = data;
            }
            _doc = doc ?? throw new InvalidDataException("GLB 缺少 JSON 块");
        }

        try
        {
            var root = _doc.RootElement;
            var scenes = root.GetProperty("scenes");
            int sceneIdx = root.TryGetProperty("scene", out var si) ? si.GetInt32() : 0;
            var sceneNodes = scenes[sceneIdx].GetProperty("nodes");

            var nodes = root.GetProperty("nodes");
            foreach (var n in sceneNodes.EnumerateArray())
                WalkNode(nodes, n.GetInt32(), Matrix3D.Identity, scene);

            Build(scene);
            scene.MaterialCount = root.TryGetProperty("materials", out var ms) ? ms.GetArrayLength() : 0;
            scene.TextureCount = _imageCache.Count;
            scene.TexturedMaterials = _texturedMaterials;
            scene.Elapsed = sw.Elapsed;
            return scene;
        }
        finally
        {
            _doc.Dispose();
            _doc = null;
        }
    }

    // ------------------------------------------------------------------ 节点遍历
    private void WalkNode(JsonElement nodes, int index, Matrix3D parent, StageScene scene)
    {
        var node = nodes[index];
        scene.NodeCount++;
        var name = node.TryGetProperty("name", out var nm) ? nm.GetString() ?? "" : $"node{index}";
        var world = ComputeLocal(node) * parent;

        if (node.TryGetProperty("mesh", out var meshProp))
        {
            var group = CategoryOf(name);
            AddMesh(meshProp.GetInt32(), world, group);
        }

        if (node.TryGetProperty("children", out var kids))
            foreach (var c in kids.EnumerateArray())
                WalkNode(nodes, c.GetInt32(), world, scene);
    }

    private static Matrix3D ComputeLocal(JsonElement node)
    {
        if (node.TryGetProperty("matrix", out var m))
        {
            var a = m.EnumerateArray().Select(v => v.GetDouble()).ToArray();
            return new Matrix3D(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7],
                                a[8], a[9], a[10], a[11], a[12], a[13], a[14], a[15]);
        }

        // 行向量约定：M = S · R · T（先缩放，再旋转，最后平移）
        var local = Matrix3D.Identity;
        if (node.TryGetProperty("scale", out var s))
        {
            var a = s.EnumerateArray().Select(v => v.GetDouble()).ToArray();
            local *= new Matrix3D(a[0], 0, 0, 0, 0, a[1], 0, 0, 0, 0, a[2], 0, 0, 0, 0, 1);
        }
        if (node.TryGetProperty("rotation", out var r))
        {
            var a = r.EnumerateArray().Select(v => v.GetDouble()).ToArray();
            local *= RotationFromQuaternion(a[0], a[1], a[2], a[3]);
        }
        if (node.TryGetProperty("translation", out var t))
        {
            var a = t.EnumerateArray().Select(v => v.GetDouble()).ToArray();
            var tr = Matrix3D.Identity;
            tr.OffsetX = a[0];
            tr.OffsetY = a[1];
            tr.OffsetZ = a[2];
            local *= tr;
        }
        return local;
    }

    /// <summary>四元数 → WPF 行向量旋转矩阵（列向量矩阵的转置）。</summary>
    private static Matrix3D RotationFromQuaternion(double x, double y, double z, double w)
    {
        double xx = x * x, yy = y * y, zz = z * z;
        return new Matrix3D(
            1 - 2 * (yy + zz), 2 * (x * y + z * w), 2 * (x * z - y * w), 0,
            2 * (x * y - z * w), 1 - 2 * (xx + zz), 2 * (y * z + x * w), 0,
            2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (xx + yy), 0,
            0, 0, 0, 1);
    }

    // ------------------------------------------------------------------ 网格
    private void AddMesh(int meshIndex, Matrix3D world, string group)
    {
        var meshes = _doc!.RootElement.GetProperty("meshes");
        var mesh = meshes[meshIndex];
        if (!mesh.TryGetProperty("primitives", out var prims)) return;

        foreach (var prim in prims.EnumerateArray())
        {
            int matIdx = prim.TryGetProperty("material", out var mp) ? mp.GetInt32() : -1;
            var key = (group, matIdx);
            if (!_builders.TryGetValue(key, out var b))
            {
                b = new Builder();
                _builders[key] = b;
            }

            var attrs = prim.GetProperty("attributes");
            var pos = ReadVec3(attrs.GetProperty("POSITION").GetInt32());
            var nor = attrs.TryGetProperty("NORMAL", out var n) ? ReadVec3(n.GetInt32()) : null;
            var uv = attrs.TryGetProperty("TEXCOORD_0", out var u) ? ReadVec2(u.GetInt32()) : null;
            var idx = prim.TryGetProperty("indices", out var ip) ? ReadIndices(ip.GetInt32())
                                                                  : Enumerable.Range(0, pos.Length).ToArray();

            int baseVertex = b.Positions.Count;
            for (int i = 0; i < pos.Length; i++)
            {
                var p = world.Transform(new Point3D(pos[i].X, pos[i].Y, pos[i].Z));
                b.Positions.Add(p);
                if (nor != null)
                {
                    var v = world.Transform(new Vector3D(nor[i].X, nor[i].Y, nor[i].Z));
                    if (v.LengthSquared > 1e-12) v.Normalize(); else v = new Vector3D(0, 1, 0);
                    b.Normals.Add(v);
                }
                b.Uvs.Add(uv != null ? new Point(uv[i].X, uv[i].Y) : new Point(0, 0));
            }
            for (int i = 0; i < idx.Length; i++) b.Indices.Add(baseVertex + idx[i]);
            _counts.Triangles += idx.Length / 3;
            _counts.Vertices += pos.Length;
        }
    }

    private void Build(StageScene scene)
    {
        var bounds = Rect3D.Empty;
        foreach (var ((group, matIdx), b) in _builders)
        {
            if (b.Indices.Count == 0) continue;

            var mesh = new MeshGeometry3D
            {
                Positions = new Point3DCollection(b.Positions),
                TriangleIndices = new Int32Collection(b.Indices),
            };
            if (b.Normals.Count == b.Positions.Count) mesh.Normals = new Vector3DCollection(b.Normals);
            if (b.Uvs.Count == b.Positions.Count) mesh.TextureCoordinates = new PointCollection(b.Uvs);
            mesh.Freeze();

            var material = GetMaterial(matIdx);
            var model = new GeometryModel3D(mesh, material)
            {
                // 场馆是从内部看的，很多面法线朝外；不给背面材质会整片消失
                BackMaterial = material,
            };
            model.Freeze();

            if (!scene.Groups.TryGetValue(group, out var g))
            {
                g = new Model3DGroup();
                scene.Groups[group] = g;
                scene.GroupTriangles[group] = 0;
            }
            g.Children.Add(model);
            scene.GroupTriangles[group] += b.Indices.Count / 3;
            bounds.Union(mesh.Bounds);
        }

        // 冻结：分组会跨线程交给 UI，未冻结会抛"另一个线程拥有该对象"
        foreach (var g in scene.Groups.Values)
        {
            if (g.CanFreeze) g.Freeze();
        }

        scene.Triangles = _counts.Triangles;
        scene.Vertices = _counts.Vertices;
        scene.Bounds = bounds;
    }

    // ------------------------------------------------------------------ 材质
    private Material GetMaterial(int index)
    {
        if (_materialCache.TryGetValue(index, out var cached)) return cached;

        var root = _doc!.RootElement;
        var group = new MaterialGroup();
        Brush albedo;
        Brush? emissiveBrush = null;
        var emissiveColor = Colors.Black;
        double emissiveStrength = 1.0;

        if (index >= 0 && root.TryGetProperty("materials", out var mats) && index < mats.GetArrayLength())
        {
            var m = mats[index];
            var color = Colors.White;
            Brush? texBrush = null;

            if (m.TryGetProperty("pbrMetallicRoughness", out var pbr))
            {
                if (pbr.TryGetProperty("baseColorFactor", out var bcf))
                {
                    var a = bcf.EnumerateArray().Select(v => v.GetDouble()).ToArray();
                    color = Color.FromArgb(
                        (byte)Math.Clamp(a.Length > 3 ? a[3] * 255 : 255, 0, 255),
                        (byte)Math.Clamp(a[0] * 255, 0, 255),
                        (byte)Math.Clamp(a[1] * 255, 0, 255),
                        (byte)Math.Clamp(a[2] * 255, 0, 255));
                }
                if (pbr.TryGetProperty("baseColorTexture", out var bct) &&
                    bct.TryGetProperty("index", out var ti))
                {
                    texBrush = GetTextureBrush(ti.GetInt32());
                }
            }
            if (m.TryGetProperty("emissiveFactor", out var ef))
            {
                var a = ef.EnumerateArray().Select(v => v.GetDouble()).ToArray();
                emissiveColor = Color.FromRgb((byte)Math.Clamp(a[0] * 255, 0, 255),
                                              (byte)Math.Clamp(a[1] * 255, 0, 255),
                                              (byte)Math.Clamp(a[2] * 255, 0, 255));
            }
            // 烘焙产出的材质是"自发光贴图"：贴图即最终画面
            if (m.TryGetProperty("emissiveTexture", out var et) && et.TryGetProperty("index", out var eti))
            {
                emissiveBrush = GetTextureBrush(eti.GetInt32());
            }
            if (m.TryGetProperty("extensions", out var ext) &&
                ext.TryGetProperty("KHR_materials_emissive_strength", out var es) &&
                es.TryGetProperty("emissiveStrength", out var esv))
            {
                emissiveStrength = esv.GetDouble();
            }

            albedo = texBrush ?? new SolidColorBrush(color);
            // 有基础色贴图或自发光贴图都算"有贴图"，否则烘焙资产会被误判成贴图丢失
            if (texBrush != null || emissiveBrush != null) _texturedMaterials++;
        }
        else
        {
            albedo = new SolidColorBrush(Color.FromRgb(0x9A, 0x9A, 0x9A));
        }

        if (albedo.CanFreeze) albedo.Freeze();

        bool bakedLook = emissiveBrush != null && albedo is not ImageBrush;
        if (bakedLook)
        {
            // 纯自发光：底色压黑，避免再叠一层光照把烘焙结果冲淡
            group.Children.Add(new DiffuseMaterial(Brushes.Black));
            group.Children.Add(new EmissiveMaterial(ScaleBrush(emissiveBrush!, Math.Min(emissiveStrength, 2.0))));
            // WPF 里纯黑区域等于"消失"（穹顶、桁架会看不见），抬一点黑位让几何可读
            group.Children.Add(new EmissiveMaterial(AmbientLift));
        }
        else
        {
            group.Children.Add(new DiffuseMaterial(albedo));
            if (emissiveBrush != null)
            {
                group.Children.Add(new EmissiveMaterial(ScaleBrush(emissiveBrush, Math.Min(emissiveStrength, 2.0) * 0.7)));
            }
            else if (emissiveColor.R > 4 || emissiveColor.G > 4 || emissiveColor.B > 4)
            {
                // WPF 没有 HDR/泛光，全强度自发光会直接爆成全白，这里压到 0.55
                double k = Math.Min(emissiveStrength, 4.0) * 0.55;
                var br = new SolidColorBrush(Color.FromRgb(
                    (byte)Math.Clamp(emissiveColor.R * k, 0, 255),
                    (byte)Math.Clamp(emissiveColor.G * k, 0, 255),
                    (byte)Math.Clamp(emissiveColor.B * k, 0, 255)));
                br.Freeze();
                group.Children.Add(new EmissiveMaterial(br));
            }
        }

        Material result = group.Children.Count == 1 ? group.Children[0] : group;
        if (result.CanFreeze) result.Freeze();
        _materialCache[index] = result;
        return result;
    }

    /// <summary>克隆一份笔刷并降低不透明度，用来压自发光强度（冻结的笔刷不能直接改）。</summary>
    private static Brush ScaleBrush(Brush src, double opacity)
    {
        var b = src.Clone();
        b.Opacity = Math.Clamp(opacity, 0, 1);
        b.Freeze();
        return b;
    }

    private Brush? GetTextureBrush(int textureIndex)
    {
        var root = _doc!.RootElement;
        if (!root.TryGetProperty("textures", out var textures)) return null;
        if (textureIndex >= textures.GetArrayLength()) return null;

        var tex = textures[textureIndex];
        if (!tex.TryGetProperty("source", out var src)) return null;
        int imgIdx = src.GetInt32();

        if (!_imageCache.TryGetValue(imgIdx, out var bmp))
        {
            bmp = DecodeImage(imgIdx);
            if (bmp == null) return null;
            _imageCache[imgIdx] = bmp;
        }

        var brush = new ImageBrush(bmp)
        {
            // 绝对映射：直接把 glTF 的 UV 当作 0..1 采样坐标
            ViewportUnits = BrushMappingMode.Absolute,
            Viewport = new Rect(0, 0, 1, 1),
            Stretch = Stretch.Fill,
            TileMode = TileMode.Tile,
        };
        brush.Freeze();
        return brush;
    }

    private BitmapSource? DecodeImage(int imageIndex)
    {
        var root = _doc!.RootElement;
        var images = root.GetProperty("images");
        if (imageIndex >= images.GetArrayLength()) return null;
        var img = images[imageIndex];

        byte[]? bytes = null;
        if (img.TryGetProperty("bufferView", out var bv))
        {
            var views = root.GetProperty("bufferViews");
            var view = views[bv.GetInt32()];
            int off = view.TryGetProperty("byteOffset", out var o) ? o.GetInt32() : 0;
            int len = view.GetProperty("byteLength").GetInt32();
            bytes = new byte[len];
            Buffer.BlockCopy(_bin, off, bytes, 0, len);
        }
        else if (img.TryGetProperty("uri", out var uri))
        {
            var u = uri.GetString() ?? "";
            if (u.StartsWith("data:", StringComparison.Ordinal))
            {
                int comma = u.IndexOf(',');
                bytes = Convert.FromBase64String(u[(comma + 1)..]);
            }
            else
            {
                var baseDir = Path.GetDirectoryName(SourcePathOfCurrentFile) ?? ".";
                var fp = Path.Combine(baseDir, Uri.UnescapeDataString(u));
                if (File.Exists(fp)) bytes = File.ReadAllBytes(fp);
            }
        }
        if (bytes == null) return null;

        try
        {
            using var ms = new MemoryStream(bytes);
            var bmp = new BitmapImage();
            bmp.BeginInit();
            bmp.CacheOption = BitmapCacheOption.OnLoad;
            bmp.StreamSource = ms;
            bmp.EndInit();
            bmp.Freeze();
            return bmp;
        }
        catch
        {
            return null;
        }
    }

    internal string SourcePathOfCurrentFile = "";

    // ------------------------------------------------------------------ accessor
    private (double X, double Y, double Z)[] ReadVec3(int accessor)
        => ReadVec(accessor, 3).Select(v => (v[0], v[1], v[2])).ToArray();

    private (double X, double Y)[] ReadVec2(int accessor)
        => ReadVec(accessor, 2).Select(v => (v[0], v[1])).ToArray();

    private double[][] ReadVec(int accessor, int components)
    {
        var (offset, count, stride, compType, type) = AccessorInfo(accessor);
        int compSize = CompSize(compType);
        int elemSize = compSize * components;
        var result = new double[count][];
        for (int i = 0; i < count; i++)
        {
            result[i] = new double[components];
            int p = offset + i * stride;
            for (int c = 0; c < components; c++)
                result[i][c] = ReadComponent(p + c * compSize, compType);
        }
        return result;
    }

    private int[] ReadIndices(int accessor)
    {
        var (offset, count, stride, compType, _) = AccessorInfo(accessor);
        var result = new int[count];
        int size = CompSize(compType);
        for (int i = 0; i < count; i++)
            result[i] = (int)ReadComponent(offset + i * stride, compType);
        return result;
    }

    private (int Offset, int Count, int Stride, int CompType, string Type) AccessorInfo(int accessor)
    {
        var root = _doc!.RootElement;
        var acc = root.GetProperty("accessors")[accessor];
        var view = root.GetProperty("bufferViews")[acc.GetProperty("bufferView").GetInt32()];
        int viewOffset = view.TryGetProperty("byteOffset", out var vo) ? vo.GetInt32() : 0;
        int accOffset = acc.TryGetProperty("byteOffset", out var ao) ? ao.GetInt32() : 0;
        int count = acc.GetProperty("count").GetInt32();
        int compSize = CompSize(acc.GetProperty("componentType").GetInt32());
        int comps = acc.GetProperty("type").GetString() switch
        {
            "SCALAR" => 1, "VEC2" => 2, "VEC3" => 3, "VEC4" => 4, "MAT4" => 16, _ => 1
        };
        int stride = view.TryGetProperty("byteStride", out var bs) ? bs.GetInt32() : compSize * comps;
        return (viewOffset + accOffset, count, stride, acc.GetProperty("componentType").GetInt32(),
                acc.GetProperty("type").GetString() ?? "SCALAR");
    }

    private static int CompSize(int componentType) => componentType switch
    {
        5120 or 5121 => 1,
        5122 or 5123 => 2,
        5125 or 5126 => 4,
        _ => 4,
    };

    private double ReadComponent(int offset, int componentType) => componentType switch
    {
        5120 => (sbyte)_bin[offset],
        5121 => _bin[offset],
        5122 => BitConverter.ToInt16(_bin, offset),
        5123 => BitConverter.ToUInt16(_bin, offset),
        5125 => BitConverter.ToUInt32(_bin, offset),
        5126 => BitConverter.ToSingle(_bin, offset),
        _ => 0,
    };

    // ------------------------------------------------------------------ 分组
    public static string CategoryOf(string name)
    {
        if (name.StartsWith("AUD_DOT", StringComparison.Ordinal)) return "观众光点";
        if (name.StartsWith("AUD_", StringComparison.Ordinal)) return "观众光点";
        if (name.StartsWith("CHR_", StringComparison.Ordinal)) return "角色";
        if (name.StartsWith("GEO-Audience", StringComparison.Ordinal)) return "观众席";
        if (name.Contains("T1", StringComparison.Ordinal) && name.StartsWith("GEO-AV3", StringComparison.Ordinal)) return "看台 1";
        if (name.Contains("T2", StringComparison.Ordinal) && name.StartsWith("GEO-AV3", StringComparison.Ordinal)) return "看台 2";
        if (name.Contains("T3", StringComparison.Ordinal) && name.StartsWith("GEO-AV3", StringComparison.Ordinal)) return "看台 3";
        if (name.StartsWith("GEO-AV3", StringComparison.Ordinal)) return "舞台区";
        if (name.StartsWith("GEO-", StringComparison.Ordinal)) return "观众席";
        if (name.StartsWith("IMG_", StringComparison.Ordinal)) return "背景板";
        if (name.StartsWith("PIX_", StringComparison.Ordinal)) return "LED 像素";
        if (name.StartsWith("RF-", StringComparison.Ordinal)) return "屋顶桁架";
        if (name.Contains("Birch", StringComparison.OrdinalIgnoreCase) ||
            name.StartsWith("scatter", StringComparison.OrdinalIgnoreCase)) return "植被";
        return "其他";
    }

    private sealed class Builder
    {
        public readonly List<Point3D> Positions = new();
        public readonly List<Vector3D> Normals = new();
        public readonly List<Point> Uvs = new();
        public readonly List<int> Indices = new();
    }

    private sealed class GeometryMeshCounts
    {
        public int Triangles;
        public int Vertices;
    }
}
