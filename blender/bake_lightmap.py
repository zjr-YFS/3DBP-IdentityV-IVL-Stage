"""3DBP / RFS 电竞馆 —— 烘焙 + 导出管线

目的：把 Blender 里看到的灯光/贴图"烤"进贴图，让任何引擎都能一模一样地还原。

两种模式：
  --mode shell   （默认，保真优先）
      按几何组把静态场馆合并 → 统一重打 Lightmap UV → Cycles 烘焙 COMBINED（最终着色结果）
      → 材质改为 Emission（自发光）→ 导出 GLB。
      结果：引擎里不需要任何灯光就能得到与 Blender 一致的外观，1 张贴图/组，性能极好。
      代价：静态灯光不可再实时改色（LED 屏、追光另用动态对象叠上去）。

  --mode lightmap（可动态调光）
      只烘漫反射光（direct+indirect，不含颜色）→ 输出 LM_*.png，
      引擎里用 baked_shell.gdshader 做 baseColor * lightmap * tint，保留重打光能力。

用法（先关掉正在编辑的那份，避免误存）：
  blender -b "D:\\新建文件夹 (4)\\RFS 225rce_uvfix_show.blend" --python bake_lightmap.py -- \
      --mode shell --size 4096 --samples 256 --out "C:\\...\\3dbp\\assets"

注意：脚本只改内存中的场景，绝不保存 .blend。
"""
import bpy
import os
import sys
import json
import time

# ------------------------------------------------------------------ 参数
def parse_args():
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    cfg = {"mode": "shell", "size": 4096, "samples": 256, "out": None, "only": None}
    i = 0
    while i < len(a):
        k = a[i]
        if k == "--mode":
            cfg["mode"] = a[i + 1]; i += 2
        elif k == "--size":
            cfg["size"] = int(a[i + 1]); i += 2
        elif k == "--samples":
            cfg["samples"] = int(a[i + 1]); i += 2
        elif k == "--out":
            cfg["out"] = a[i + 1]; i += 2
        elif k == "--only":
            cfg["only"] = a[i + 1].split(","); i += 2
        else:
            i += 1
    if not cfg["out"]:
        cfg["out"] = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets"))
    return cfg


CFG = parse_args()
OUT = os.path.abspath(CFG["out"])
LM_DIR = os.path.join(OUT, "lightmaps")
BUILD_DIR = os.path.join(OUT, "build")
os.makedirs(LM_DIR, exist_ok=True)
os.makedirs(BUILD_DIR, exist_ok=True)

# 不参与烘焙/导出的集合（隐藏杂物、旧观众席）
EXCLUDE_COLLECTIONS = {"COL_Clutter_Hidden", "COL_Audience_OLD", "COL_Camera", "COL_FinalCam", "Collection"}

# 例外：这两块是环场 RFS 大屏，虽然挂在"旧观众席"集合里，但画面上必须有
EXTRA_OBJECTS = {"GEO-Audience-LED-Red", "GEO-Audience-LED-Blue"}

# 按前缀补充：带 RFS 品牌的照片板挂在兜底集合 "Collection" 里，按组补进来
EXTRA_PREFIXES = {"stage": ("IMG_",)}

# 几何分组：同组会被合并 + 共用一张光照贴图
GROUPS = {
    "shell": {  # 场馆壳体：墙、地、顶、桁架、LED 像素屏
        "collections": {"COL_Roof", "COL_Truss", "COL_Stage_Chairs", "COL_Reflection", "COL_Atmosphere"},
        "size": CFG["size"],
    },
    "audience": {  # 观众席 + 座椅
        "collections": {"COL_Audience", "COL_AudienceLights"},
        "size": max(1024, CFG["size"] // 2),
    },
    "stage": {  # 舞台家具 + 灯具外壳
        "collections": {"COL_RigFixtures", "COL_RigLights", "COL_ShowLights", "COL_PixelLights"},
        "size": max(1024, CFG["size"] // 2),
    },
    "characters": {  # 角色（静态姿势烘焙；若要动画，改走 lightmap 模式）
        "collections": {"COL_Characters"},
        "size": 1024,
    },
}

scene = bpy.context.scene
scene.render.engine = 'CYCLES'
scene.cycles.device = 'GPU'
scene.cycles.samples = CFG["samples"]
scene.cycles.use_denoising = True
scene.render.bake.margin = 16
scene.render.bake.use_clear = True
scene.render.bake.use_selected_to_active = False

if CFG["mode"] == "shell":
    # 烘"最终着色"：直接光 + 间接光 + 颜色 + 自发光，等于把 EEVEE 画面固化成贴图
    scene.render.bake.use_pass_direct = True
    scene.render.bake.use_pass_indirect = True
    scene.render.bake.use_pass_color = True
else:
    # 只烘光照，保留 PBR 底色，引擎里还能重打光
    scene.render.bake.use_pass_direct = True
    scene.render.bake.use_pass_indirect = True
    scene.render.bake.use_pass_color = False


def log(*a):
    print("[bake]", *a, flush=True)


def enable_all_collections():
    """集合被 exclude / 隐藏时，物体能读尺寸但选不进 join，
    结果就只有角色被合并，穹顶整块遗漏。这里全部打开。"""
    def walk(lc):
        lc.exclude = False
        lc.hide_viewport = False
        lc.collection.hide_viewport = False
        lc.collection.hide_render = False
        for ch in lc.children:
            walk(ch)
    walk(bpy.context.view_layer.layer_collection)
    log("collections enabled")


def hide_unwanted():
    for ob in bpy.data.objects:
        cols = {c.name for c in ob.users_collection}
        if ob.type in {'CAMERA', 'LIGHT'}:
            continue
        ob.hide_render = bool(cols & EXCLUDE_COLLECTIONS)


def collect_group(col_names):
    obs = []
    for ob in bpy.data.objects:
        if ob.type != 'MESH':
            continue
        cols = {c.name for c in ob.users_collection}
        # 注意：不要按 hide_render 过滤。作者常把屋顶/桁架设为"渲染不可见"（方便看内部打光），
        # 一过滤就会把穹顶整块漏掉，出来只剩一圈看台。
        if cols & col_names or ob.name in EXTRA_OBJECTS:
            ob.hide_render = False
            ob.hide_set(False)
            obs.append(ob)
    return obs


def freeze_object(ob):
    """把父级变换、旋转、缩放、修改器全部固化进网格数据。
    不这么做的话，join 会按"活动物体的局部空间"换算顶点，
    层级里有缩放/父级时几何会被整体缩掉（本项目的穹顶就是这样蒸发的）。"""
    bpy.ops.object.select_all(action='DESELECT')
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    if ob.parent:
        bpy.ops.object.parent_clear(type='CLEAR_KEEP_TRANSFORM')
    # 共享网格（多个角色共用一个 mesh）不能 transform_apply，先做单用户化
    if ob.data is not None and ob.data.users > 1:
        bpy.ops.object.make_single_user(object=True, obdata=True, material=False)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    if ob.modifiers:
        # 穹顶/桁架靠修改器生成，视口里可能被关掉；不强制打开，convert 出来只剩基础网格
        for m in ob.modifiers:
            m.show_viewport = True
            m.show_render = True
        bpy.ops.object.convert(target='MESH')


def join_group(obs, name):
    """把一组网格合并成一个对象（保留所有材质槽）。"""
    if not obs:
        return None
    for ob in obs:
        freeze_object(ob)
        log("  freeze:", ob.name, "dim=%s" % (tuple(round(v, 1) for v in ob.dimensions),))

    bpy.ops.object.select_all(action='DESELECT')
    for ob in obs:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]
    if len(obs) > 1:
        bpy.ops.object.join()
    merged = bpy.context.view_layer.objects.active
    merged.name = name
    merged.data.name = name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    log("merged:", merged.name, "dim=%s" % (tuple(round(v, 1) for v in merged.dimensions),))
    return merged


def unpack_uv(ob):
    """新建/重建 Lightmap UV 通道（第 2 套 UV）。"""
    bpy.ops.object.select_all(action='DESELECT')
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    # 已经存在旧的 Lightmap 层则先删掉，保证可重复执行
    old = ob.data.uv_layers.get("Lightmap")
    if old is not None:
        ob.data.uv_layers.remove(old)
    bpy.ops.uv.lightmap_pack(
        PREF_CONTEXT='ALL_FACES',
        PREF_PACK_IN_ONE=True,
        PREF_NEW_UVLAYER=True,
        PREF_BOX_DIV=12,
        PREF_MARGIN_DIV=0.2,
    )
    bpy.ops.object.mode_set(mode='OBJECT')
    ob.data.uv_layers[-1].name = "Lightmap"
    log("uv2 ok:", ob.name, "faces=%d" % len(ob.data.polygons))


def make_target_image(name, size):
    img = bpy.data.images.get(name) or bpy.data.images.new(name, size, size, alpha=False, float_buffer=False)
    img.generated_color = (0, 0, 0, 1)
    return img


def attach_image_node(ob, img, bake_uv="Lightmap"):
    """给对象所有材质挂上同一张目标贴图，并设为激活节点（烘焙写入点）。"""
    for slot in ob.material_slots:
        mat = slot.material
        if not mat:
            continue
        mat.use_nodes = True
        nt = mat.node_tree
        node = nt.nodes.get("BAKE_TARGET")
        if node is None:
            node = nt.nodes.new("ShaderNodeTexImage")
            node.name = "BAKE_TARGET"
            node.label = "BAKE_TARGET"
        node.image = img
        node.select = True
        nt.nodes.active = node
        # 让贴图节点读取第 2 套 UV
        uvmap = nt.nodes.get("BAKE_UV") or nt.nodes.new("ShaderNodeUVMap")
        uvmap.name = "BAKE_UV"
        uvmap.uv_map = bake_uv
        for link in list(nt.links):
            if link.to_node == node and link.to_socket.name == "Vector":
                nt.links.remove(link)
        nt.links.new(uvmap.outputs["UV"], node.inputs["Vector"])


def bake_object(ob, bake_type):
    bpy.ops.object.select_all(action='DESELECT')
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    try:
        bpy.ops.object.bake(type=bake_type, use_clear=True, margin=16)
    except RuntimeError as e:
        # GPU 不可用（无 OptiX/CUDA 设备）时退回 CPU，慢但能出图
        log("GPU 烘焙失败，切 CPU:", e)
        scene.cycles.device = 'CPU'
        bpy.ops.object.bake(type=bake_type, use_clear=True, margin=16)


def save_image(img, path):
    """关键：用 save_render 而不是 save —— 它会过一遍场景的色彩管理（AgX + 曝光），
    出来的贴图才是"你在 Blender 里看到的画面"，否则是线性值，整体偏暗发灰。"""
    scene.render.image_settings.file_format = 'PNG'
    scene.render.image_settings.color_mode = 'RGB'
    scene.render.image_settings.color_depth = '8'
    img.save_render(filepath=path, scene=scene)
    log("saved", path, "%dKB" % (os.path.getsize(path) // 1024))


def convert_to_emission(ob, img):
    """shell 模式：材质改成自发光 = 烘焙贴图，引擎里无需灯光。"""
    for slot in ob.material_slots:
        mat = slot.material
        if not mat:
            continue
        nt = mat.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        emit = nt.nodes.new("ShaderNodeEmission")
        tex = nt.nodes.new("ShaderNodeTexImage")
        uvm = nt.nodes.new("ShaderNodeUVMap")
        uvm.uv_map = "Lightmap"
        tex.image = img
        tex.interpolation = 'Smart'
        emit.inputs["Strength"].default_value = 1.0
        nt.links.new(uvm.outputs["UV"], tex.inputs["Vector"])
        nt.links.new(tex.outputs["Color"], emit.inputs["Color"])
        nt.links.new(emit.outputs["Emission"], out.inputs["Surface"])
        mat.blend_method = getattr(mat, "blend_method", 'OPAQUE')


def export_glb(name):
    path = os.path.join(BUILD_DIR, name)
    # 只导出合并后的 STATIC_* 对象：否则原场景 800+ 个体也会一起导出，
    # 几何翻倍、远处的桦树林还会把包围盒撑到 ±180。
    bpy.ops.object.select_all(action='DESELECT')
    statics = [o for o in bpy.data.objects if o.name.startswith("STATIC_") and o.type == 'MESH']
    if not statics:
        log("没有 STATIC_ 对象，放弃导出")
        return None
    for o in statics:
        o.hide_set(False)
        o.select_set(True)
    bpy.context.view_layer.objects.active = statics[0]
    log("导出对象:", [o.name for o in statics])

    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format='GLB',
        use_selection=True,
        export_apply=True,          # 应用修改器（细分/镜像）
        export_yup=True,
        export_texcoords=True,
        export_normals=True,
        export_materials='EXPORT',
        export_image_format='AUTO',
        export_cameras=False,
        export_lights=False,        # 灯光走 lights.json 数据驱动
        # 这是静态场馆：关掉动画/骨骼，否则导出会给 145 个 Action 逐帧采样，慢到不可用
        export_animations=False,
        export_skins=False,
        export_morph=False,
        use_visible=False,
    )
    log("GLB:", path, "%.1fMB" % (os.path.getsize(path) / 1048576))
    return path


# ------------------------------------------------------------------ 主流程
def main():
    t0 = time.time()
    enable_all_collections()
    hide_unwanted()
    manifest = {"mode": CFG["mode"], "groups": [], "source": bpy.data.filepath}

    for gname, g in GROUPS.items():
        if CFG["only"] and gname not in CFG["only"]:
            continue
        obs = collect_group(g["collections"])
        for pfx in EXTRA_PREFIXES.get(gname, ()):
            for ob in bpy.data.objects:
                if ob.type == 'MESH' and ob.name.startswith(pfx) and ob not in obs:
                    ob.hide_render = False
                    ob.hide_set(False)
                    obs.append(ob)
            log("extra by prefix", pfx, sum(1 for o in obs if o.name.startswith(pfx)))
        if not obs:
            log("skip empty group:", gname)
            continue
        log("group", gname, "objects=%d" % len(obs))
        merged = join_group(obs, "STATIC_" + gname)
        unpack_uv(merged)
        img = make_target_image("LM_" + gname, g["size"])
        attach_image_node(merged, img)
        bake_object(merged, 'COMBINED' if CFG["mode"] == "shell" else 'DIFFUSE')

        png = os.path.join(LM_DIR, "LM_%s.png" % gname)
        save_image(img, png)
        if CFG["mode"] == "shell":
            convert_to_emission(merged, img)
        manifest["groups"].append({
            "group": gname, "object": merged.name, "lightmap": png, "size": g["size"],
            "tris": len(merged.data.loop_triangles),
        })

    hide_unwanted()
    glb = export_glb("rfs_stage_%s.glb" % CFG["mode"])
    manifest["glb"] = glb
    manifest["seconds"] = round(time.time() - t0, 1)
    mp = os.path.join(OUT, "bake_manifest.json")
    with open(mp, "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=1)
    log("DONE in %.1fs ->" % (time.time() - t0), mp)


main()
