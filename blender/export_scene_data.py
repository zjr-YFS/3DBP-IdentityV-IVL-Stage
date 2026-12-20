"""3DBP / RFS 电竞馆 —— 场景数据导出器（只读，不修改 .blend）

用途：
  把 Blender 里的 机位(Camera) 与 灯光(Light) 导出成引擎侧可直接读取的 JSON。
  引擎不依赖 glTF 的灯光扩展，而是用本 JSON 数据重建，避免单位/轴向/能量换算失控。

用法：
  blender -b "D:\\新建文件夹 (4)\\RFS 225rce_uvfix_show.blend" --python export_scene_data.py -- <输出目录>
"""
import bpy
import json
import math
import os
import sys

from mathutils import Matrix, Vector

# 输出目录：命令行 -- 之后的第一个参数，默认脚本同级 assets/
argv = sys.argv
out_dir = None
if "--" in argv:
    rest = argv[argv.index("--") + 1:]
    if rest:
        out_dir = rest[0]
if not out_dir:
    out_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")
out_dir = os.path.abspath(out_dir)
os.makedirs(out_dir, exist_ok=True)

# Blender(Z-up) -> glTF/Godot(Y-up) 的轴变换： (x, y, z) -> (x, z, -y)
S = Matrix(((1, 0, 0, 0),
            (0, 0, 1, 0),
            (0, -1, 0, 0),
            (0, 0, 0, 1)))
S_inv = S.inverted()


def to_engine(ob):
    """世界矩阵 + 位置 + 四元数，全部转到引擎坐标系。"""
    m = S @ ob.matrix_world @ S_inv
    loc, quat, scale = m.decompose()
    return {
        "position": [round(v, 5) for v in loc],
        "quaternion": [round(v, 6) for v in (quat.w, quat.x, quat.y, quat.z)],
        "scale": [round(v, 5) for v in scale],
    }


def to_engine_vec(v):
    """方向向量：Blender(Z-up) -> 引擎(Y-up)，(x,y,z) -> (x, z, -y)。"""
    return [round(v.x, 6), round(v.z, 6), round(-v.y, 6)]


sc = bpy.context.scene
report_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "scene_report.json")
meta = {}
if os.path.exists(report_path):
    with open(report_path, encoding="utf-8") as f:
        meta = json.load(f)

# ---------------------------------------------------------------- 相机
cams = []
for ob in bpy.data.objects:
    if ob.type != 'CAMERA':
        continue
    cam = ob.data
    rot = ob.matrix_world.to_3x3()
    fwd = rot @ Vector((0, 0, -1))   # 相机看向 -Z
    upv = rot @ Vector((0, 1, 0))    # 相机上方 +Y
    entry = {
        "name": ob.name,
        "collections": [c.name for c in ob.users_collection],
        **to_engine(ob),
        # 直接给方向向量，引擎不必再还原四元数（避免坐标系共轭算错）
        "forward": to_engine_vec(fwd),
        "up": to_engine_vec(upv),
        "lens_mm": round(cam.lens, 4),
        "sensor_fit": cam.sensor_fit,
        "sensor_width": round(cam.sensor_width, 4),
        "sensor_height": round(cam.sensor_height, 4),
        "clip_start": round(cam.clip_start, 3),
        "clip_end": round(cam.clip_end, 3),
        # 垂直/水平视场角（度），引擎里 Camera3D.fov 用垂直
        "fov_x_deg": round(math.degrees(cam.angle_x), 4),
        "fov_y_deg": round(math.degrees(cam.angle_y), 4),
        "is_final": "COL_FinalCam" in [c.name for c in ob.users_collection],
    }
    cams.append(entry)
cams.sort(key=lambda c: (not c["is_final"], c["name"]))

# ---------------------------------------------------------------- 灯光
lights = []
for ob in bpy.data.objects:
    if ob.type != 'LIGHT':
        continue
    L = ob.data
    lrot = ob.matrix_world.to_3x3()
    lfwd = lrot @ Vector((0, 0, -1))   # 灯光发射方向 -Z（与 Blender 一致）
    lup = lrot @ Vector((0, 1, 0))
    e = {
        "name": ob.name,
        "collections": [c.name for c in ob.users_collection],
        "light_type": L.type,
        **to_engine(ob),
        # 与相机相同：用方向向量，不靠被共轭过的四元数反推
        "forward": to_engine_vec(lfwd),
        "up": to_engine_vec(lup),
        "energy_w": round(L.energy, 3),
        "color": [round(c, 5) for c in L.color],
        "use_shadow": bool(L.use_shadow),
        "soft_size_m": round(getattr(L, "shadow_soft_size", 0.0), 4),
    }
    if L.type == 'SPOT':
        e["spot_size_deg"] = round(math.degrees(L.spot_size), 3)
        e["spot_blend"] = round(L.spot_blend, 4)
    if L.type == 'AREA':
        e["area_size_m"] = round(getattr(L, "size", 0.0), 3)
        e["area_size_y_m"] = round(getattr(L, "size_y", 0.0), 3)
        e["shape"] = L.shape
    lights.append(e)
lights.sort(key=lambda x: -x["energy_w"])

# ---------------------------------------------------------------- 集合清单
collections = []
for c in bpy.data.collections:
    objs = [o.name for o in c.objects]
    collections.append({
        "name": c.name,
        "object_count": len(objs),
        "tris": sum(len(o.data.loop_triangles) for o in c.objects
                    if o.type == 'MESH' and (o.data.calc_loop_triangles() or True)),
    })

# ---------------------------------------------------------------- 材质分类（移植最脏的一环）
mat_report = []
for m in bpy.data.materials:
    kinds = set()
    if m.use_nodes and m.node_tree:
        for n in m.node_tree.nodes:
            kinds.add(n.type)
            if n.type == 'BSDF_PRINCIPLED':
                if n.inputs.get("Transmission Weight") and n.inputs["Transmission Weight"].default_value > 0.01:
                    kinds.add("HAS_TRANSMISSION")
                if n.inputs.get("Emission Strength") and n.inputs["Emission Strength"].default_value > 0.01:
                    kinds.add("HAS_EMISSION")
                if n.inputs.get("Alpha") and n.inputs["Alpha"].default_value < 0.999:
                    kinds.add("HAS_ALPHA")
    mat_report.append({
        "name": m.name,
        "node_types": sorted(kinds),
        "needs_manual": ("MIX_SHADER" in kinds and "BSDF_TRANSPARENT" in kinds),
    })

view = sc.view_settings
payload = {
    "source_blend": bpy.data.filepath,
    "blender_version": bpy.app.version_string,
    "render": {
        "engine": sc.render.engine,
        "resolution": [sc.render.resolution_x, sc.render.resolution_y],
        "fps": sc.render.fps,
        "frame_range": [sc.frame_start, sc.frame_end],
        "view_transform": view.view_transform,
        "look": view.look,
        "exposure": round(view.exposure, 4),
        "display_device": sc.display_settings.display_device,
    },
    "scene_stats": {
        "objects": len(bpy.data.objects),
        "tris": meta.get("total_tris"),
        "verts": meta.get("total_verts"),
        "materials": len(bpy.data.materials),
        "images": len([i for i in bpy.data.images if i.name != 'Render Result']),
        "cameras": len(cams),
        "lights": len(lights),
    },
    "cameras": cams,
    "lights": lights,
    "collections": collections,
    "materials": mat_report,
}


def dump(name, obj):
    p = os.path.join(out_dir, name)
    with open(p, "w", encoding="utf-8") as f:
        json.dump(obj, f, ensure_ascii=False, indent=1)
    print("WROTE:", p, os.path.getsize(p))


dump("stage_scene.json", payload)
dump("cameras.json", {"cameras": cams, "render": payload["render"]})
dump("lights.json", {"lights": lights})
dump("materials.json", {"materials": mat_report})
print("DONE cameras=%d lights=%d materials=%d" % (len(cams), len(lights), len(mat_report)))
