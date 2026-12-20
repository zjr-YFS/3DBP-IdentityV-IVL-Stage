"""Build a high-detail PBR log/plank cabin ("电竞舱 / 小木屋") for the 3DBP RFS arena.

Run:
  blender -b --python 3dbp/blender/build_cabin.py -- <out.glb>

Output: single joined mesh "HQ_Cabin" with PBR materials textured by real CC0
scans from ambientCG (WoodSiding009, WoodSiding013, WoodFloor064).

Coordinates (Blender): X width, -Y = front, Z up.  Feet on Z=0.
The Godot side places copies at the six original hut anchors and hides the
old low-poly GEO-Audience-Hut* meshes.
"""
import bpy
import bmesh
import math
import os
import random
import sys
from mathutils import Euler, Matrix, Vector

random.seed(20261219)

argv = sys.argv
out_glb = None
if "--" in argv:
    rest = argv[argv.index("--") + 1:]
    if rest:
        out_glb = os.path.abspath(rest[0])
if not out_glb:
    out_glb = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "assets", "build", "hq_cabin.glb"))
os.makedirs(os.path.dirname(out_glb), exist_ok=True)

TEX_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "assets", "source_textures"))
PREFIX = "HQ_Cabin"

# ---------------------------------------------------------------- clean scene
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = 'METRIC'

PARTS = []


# ---------------------------------------------------------------- materials
def _bsdf(mat):
    return mat.node_tree.nodes.get("Principled BSDF")


def mat_plain(name, color, metallic=0.0, roughness=0.7, emission=None, emission_strength=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = _bsdf(m)
    b.inputs["Base Color"].default_value = (*color, 1.0)
    b.inputs["Metallic"].default_value = metallic
    b.inputs["Roughness"].default_value = roughness
    if emission is not None:
        b.inputs["Emission Color"].default_value = (*emission, 1.0)
        b.inputs["Emission Strength"].default_value = emission_strength
    return m


def mat_pbr(name, color_file, normal_file=None, roughness=0.8, normal_strength=0.9, metallic=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = _bsdf(m)
    b.inputs["Roughness"].default_value = roughness
    b.inputs["Metallic"].default_value = metallic
    img = bpy.data.images.load(os.path.join(TEX_DIR, color_file), check_existing=True)
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image = img
    t.location = (-520, 220)
    nt.links.new(t.outputs["Color"], b.inputs["Base Color"])
    if normal_file and os.path.exists(os.path.join(TEX_DIR, normal_file)):
        nimg = bpy.data.images.load(os.path.join(TEX_DIR, normal_file), check_existing=True)
        try:
            nimg.colorspace_settings.name = 'Non-Color'
        except Exception:
            pass
        ntex = nt.nodes.new("ShaderNodeTexImage")
        ntex.image = nimg
        ntex.location = (-620, -240)
        nmap = nt.nodes.new("ShaderNodeNormalMap")
        nmap.location = (-320, -240)
        nmap.inputs["Strength"].default_value = normal_strength
        nt.links.new(ntex.outputs["Color"], nmap.inputs["Color"])
        nt.links.new(nmap.outputs["Normal"], b.inputs["Normal"])
    return m


M = {}
M["wall"] = mat_pbr(PREFIX + "_WallCedar", "WoodSiding009_Cedar.jpg", "WoodSiding009_NormalGL.jpg", 0.86, 1.0)
M["wall_alt"] = mat_pbr(PREFIX + "_WallWalnut", "WoodSiding009_Walnut.jpg", "WoodSiding009_NormalGL.jpg", 0.84, 1.0)
M["trim"] = mat_pbr(PREFIX + "_TrimDark", "WoodSiding009_Trim.jpg", "WoodSiding009_NormalGL.jpg", 0.78, 0.8)
M["door"] = mat_pbr(PREFIX + "_DoorWood", "WoodSiding009_Walnut.jpg", "WoodSiding009_NormalGL.jpg", 0.72, 0.9)
M["roof"] = mat_pbr(PREFIX + "_RoofShingle", "WoodShingles013_Roof.jpg", "WoodShingles013_NormalGL.jpg", 0.92, 1.1)
M["floor"] = mat_pbr(PREFIX + "_Floor", "WoodFloor064_Floor.jpg", "WoodFloor064_NormalGL.jpg", 0.66, 0.7)
M["iron"] = mat_plain(PREFIX + "_WroughtIron", (0.055, 0.06, 0.07), 0.88, 0.36)
M["stone"] = mat_plain(PREFIX + "_FieldStone", (0.33, 0.32, 0.30), 0.0, 0.95)
M["stone_dark"] = mat_plain(PREFIX + "_FieldStoneDark", (0.20, 0.20, 0.19), 0.0, 0.96)
M["glass_dark"] = mat_plain(PREFIX + "_GlassDark", (0.035, 0.07, 0.09), 0.30, 0.08)
M["glass_warm"] = mat_plain(PREFIX + "_GlassWarm", (0.95, 0.62, 0.32), 0.0, 0.25, (1.0, 0.55, 0.22), 1.65)
M["glass_cool"] = mat_plain(PREFIX + "_GlassCool", (0.32, 0.72, 0.96), 0.0, 0.22, (0.20, 0.62, 1.0), 1.7)
M["led_cyan"] = mat_plain(PREFIX + "_LED_Cyan", (0.03, 0.20, 0.28), 0.0, 0.3, (0.12, 0.78, 1.0), 3.6)
M["led_amber"] = mat_plain(PREFIX + "_LED_Amber", (0.55, 0.26, 0.06), 0.0, 0.3, (1.0, 0.46, 0.12), 3.0)
M["led_red"] = mat_plain(PREFIX + "_LED_Red", (0.5, 0.05, 0.04), 0.0, 0.3, (1.0, 0.10, 0.06), 3.0)
M["cloth"] = mat_plain(PREFIX + "_ClothRed", (0.30, 0.045, 0.04), 0.0, 0.92)
M["cloth_dark"] = mat_plain(PREFIX + "_MatDark", (0.045, 0.05, 0.06), 0.0, 0.95)
M["sign"] = mat_plain(PREFIX + "_SignPlate", (0.025, 0.03, 0.04), 0.45, 0.30)
M["gold"] = mat_plain(PREFIX + "_Brass", (0.82, 0.58, 0.24), 0.92, 0.28)
M["ceramic"] = mat_plain(PREFIX + "_Ceramic", (0.82, 0.79, 0.72), 0.0, 0.30)
M["bottle_green"] = mat_plain(PREFIX + "_BottleGreen", (0.05, 0.20, 0.11), 0.1, 0.12)
M["bottle_amber"] = mat_plain(PREFIX + "_BottleAmber", (0.38, 0.18, 0.04), 0.1, 0.12)
M["shutter"] = mat_plain(PREFIX + "_ShutterGreen", (0.065, 0.14, 0.11), 0.0, 0.82)
M["shrub"] = mat_plain(PREFIX + "_Shrub", (0.07, 0.18, 0.06), 0.0, 0.95)
M["flower"] = mat_plain(PREFIX + "_Flower", (0.82, 0.10, 0.08), 0.0, 0.8)
M["flower_y"] = mat_plain(PREFIX + "_FlowerYellow", (0.92, 0.64, 0.12), 0.0, 0.8)
M["soot"] = mat_plain(PREFIX + "_Soot", (0.015, 0.013, 0.012), 0.0, 1.0)


# ---------------------------------------------------------------- geometry helpers
def _uv_box(bm, scale, offset=(0.0, 0.0)):
    uv = bm.loops.layers.uv.verify()
    for f in bm.faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in f.loops:
            co = loop.vert.co
            if ax >= ay and ax >= az:
                u, v = co.y, co.z
            elif ay >= ax and ay >= az:
                u, v = co.x, co.z
            else:
                u, v = co.x, co.y
            loop[uv].uv = (u * scale + offset[0], v * scale + offset[1])


def _finish_bm(bm, name, mat, smooth=False):
    mesh = bpy.data.meshes.new(name)
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()
    ob = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(ob)
    mesh.materials.append(mat)
    if smooth:
        for p in mesh.polygons:
            p.use_smooth = True
    PARTS.append(ob)
    return ob


def rbox(name, size, loc, mat, rot=(0.0, 0.0, 0.0), bevel=0.0, uv_scale=0.55, uv_off=(0.0, 0.0)):
    """Box with world-space box-projected UVs (so textures continue across parts)."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    sx, sy, sz = size
    bmesh.ops.scale(bm, verts=bm.verts, vec=(sx, sy, sz))
    if bevel > 0.0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=1, affect='EDGES', clamp_overlap=True)
    bm.transform(Euler(rot, 'XYZ').to_matrix().to_4x4())
    bmesh.ops.translate(bm, verts=bm.verts, vec=loc)
    _uv_box(bm, uv_scale, uv_off)
    return _finish_bm(bm, name, mat)


def cyl(name, radius, depth, loc, mat, rot=(0.0, 0.0, 0.0), segments=24, smooth=True, bevel=0.0, uv_scale=0.6, r2=None, cap=True):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=cap, cap_tris=False, segments=segments,
                          radius1=radius, radius2=radius if r2 is None else r2, depth=depth)
    if bevel > 0.0:
        edges = [e for e in bm.edges if abs(e.verts[0].co.z - e.verts[1].co.z) < 1e-5]
        if edges:
            bmesh.ops.bevel(bm, geom=edges, offset=bevel, segments=1, affect='EDGES', clamp_overlap=True)
    bm.transform(Euler(rot, 'XYZ').to_matrix().to_4x4())
    bmesh.ops.translate(bm, verts=bm.verts, vec=loc)
    uv = bm.loops.layers.uv.verify()
    for f in bm.faces:
        for loop in f.loops:
            co = loop.vert.co
            ang = math.atan2(co.y - loc[1], co.x - loc[0])
            if abs(f.normal.z) > 0.75:
                loop[uv].uv = ((co.x - loc[0]) * uv_scale, (co.y - loc[1]) * uv_scale)
            else:
                loop[uv].uv = (ang * radius * uv_scale, co.z * uv_scale)
    return _finish_bm(bm, name, mat, smooth)


def sphere(name, radius, loc, mat, seg=14, rings=8, scale=(1.0, 1.0, 1.0)):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=seg, v_segments=rings, radius=radius)
    bmesh.ops.scale(bm, verts=bm.verts, vec=scale)
    bmesh.ops.translate(bm, verts=bm.verts, vec=loc)
    _uv_box(bm, 0.8)
    return _finish_bm(bm, name, mat, True)


def prism(name, profile_xz, y0, y1, mat, uv_scale=0.55):
    bm = bmesh.new()
    front = [bm.verts.new((x, y0, z)) for x, z in profile_xz]
    back = [bm.verts.new((x, y1, z)) for x, z in profile_xz]
    n = len(profile_xz)
    bm.faces.new(list(reversed(front)))
    bm.faces.new(back)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((front[i], front[j], back[j], back[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    _uv_box(bm, uv_scale)
    return _finish_bm(bm, name, mat)


# ---------------------------------------------------------------- dimensions
W, D = 4.20, 3.90
HX, HY = W / 2, D / 2
BASE = 0.26                         # foundation top / deck top
WALL_TOP = 2.86
EAVE_X = 2.38
EAVE_Z = 2.76
PEAK_Z = 4.06
RUN = EAVE_X
RISE = PEAK_Z - EAVE_Z
ANG = math.atan2(RISE, RUN)
SLOPE = math.hypot(RUN, RISE)
ROOF_LEN = D + 0.95
ROOF_Y = 0.0
SIN_A, COS_A = math.sin(ANG), math.cos(ANG)

FRONT_Y = -HY - 0.035
DOOR_HW = 0.68
DOOR_TOP = 2.25
FRONT_WIN = [(-1.50, 0.82, 1.02, 1.94), (1.50, 0.82, 1.02, 1.94)]  # cx, w, z0, z1
SIDE_WIN = [(-0.18, 0.88, 1.06, 1.96)]  # cy, w, z0, z1

# ---------------------------------------------------------------- foundation / deck
rbox("foundation", (W + 0.34, D + 0.28, BASE), (0, 0, BASE / 2), M["stone"], bevel=0.035, uv_scale=0.5)
rbox("foundation_top", (W + 0.46, D + 0.38, 0.07), (0, 0, BASE - 0.01), M["stone_dark"], bevel=0.02, uv_scale=0.5)

# individual foundation stones on the visible front/sides (relief)
for side in (-1, 1):
    for i in range(7):
        sx = side * (HX + 0.17)
        sy = -HY + 0.25 + i * 0.60 + random.uniform(-0.035, 0.035)
        sw = 0.50 + random.uniform(-0.05, 0.07)
        sh = 0.18 + random.uniform(-0.02, 0.025)
        rbox("stone_side", (0.12, sw, sh), (sx, sy, 0.06 + (i % 2) * 0.085), M["stone_dark"] if i % 3 == 0 else M["stone"], bevel=0.035, uv_scale=0.5)
for i in range(7):
    rbox("stone_front", (0.56 + random.uniform(-0.06, 0.06), 0.12, 0.19),
         (-HX - 0.12 + i * 0.74, -HY - 0.17, 0.085 + (i % 2) * 0.075), M["stone_dark"] if i % 2 else M["stone"], bevel=0.035, uv_scale=0.5)

# porch deck
rbox("deck", (W + 0.16, 0.98, 0.11), (0, -HY - 0.48, BASE - 0.045), M["floor"], bevel=0.015, uv_scale=0.82)
for i in range(9):  # deck board shadow lines / trim joists ends
    rbox("deck_joist_end", (0.115, 0.05, 0.10), (-HX - 0.03 + i * 0.53, -HY - 0.985, BASE - 0.055), M["trim"], bevel=0.012, uv_scale=0.6)
# steps
rbox("step1", (2.05, 0.36, 0.125), (0, -HY - 1.14, 0.185), M["floor"], bevel=0.02, uv_scale=0.8)
rbox("step2", (2.30, 0.38, 0.12), (0, -HY - 1.49, 0.115), M["stone_dark"], bevel=0.025, uv_scale=0.6)

# ---------------------------------------------------------------- walls: backing + clapboard strips
BACK_Y = HY + 0.02
SIDE_X = HX + 0.02
ZT = 2.92
# backing segments (front has real door opening, windows are lit overlay assemblies)
rbox("back_front_L", (HX - DOOR_HW, 0.04, ZT - BASE), (-(HX + DOOR_HW) / 2, -HY, (ZT + BASE) / 2), M["wall_alt"], uv_scale=0.55)
rbox("back_front_R", (HX - DOOR_HW, 0.04, ZT - BASE), ((HX + DOOR_HW) / 2, -HY, (ZT + BASE) / 2), M["wall_alt"], uv_scale=0.55)
rbox("back_front_T", (DOOR_HW * 2, 0.04, ZT - DOOR_TOP), (0, -HY, (ZT + DOOR_TOP) / 2), M["wall_alt"], uv_scale=0.55)
rbox("back_rear", (W, 0.04, ZT - BASE + 0.04), (0, HY, (ZT + BASE) / 2), M["wall_alt"], uv_scale=0.55)
rbox("back_left", (0.04, D, ZT - BASE + 0.04), (-HX, 0, (ZT + BASE) / 2), M["wall_alt"], uv_scale=0.55)
rbox("back_right", (0.04, D, ZT - BASE + 0.04), (HX, 0, (ZT + BASE) / 2), M["wall_alt"], uv_scale=0.55)


def split_intervals(a, b, holes):
    segs = [(a, b)]
    for h0, h1 in holes:
        nxt = []
        for s0, s1 in segs:
            if h1 <= s0 or h0 >= s1:
                nxt.append((s0, s1))
            else:
                if h0 > s0:
                    nxt.append((s0, h0))
                if h1 < s1:
                    nxt.append((h1, s1))
        segs = nxt
    return [(x, y) for x, y in segs if y - x > 0.055]


ROW_H, ROW_GAP = 0.175, 0.013


def clap_rows_front(y_plane):
    z = BASE + 0.015
    idx = 0
    while z + ROW_H <= 2.90:
        holes = []
        if z < DOOR_TOP + 0.04 and z + ROW_H > BASE:
            holes.append((-DOOR_HW - 0.04, DOOR_HW + 0.04))
        for cx, cw, z0, z1 in FRONT_WIN:
            if z < z1 + 0.03 and z + ROW_H > z0 - 0.03:
                holes.append((cx - cw / 2 - 0.04, cx + cw / 2 + 0.04))
        for a, b in split_intervals(-HX - 0.02, HX + 0.02, holes):
            # break long runs into realistic board lengths
            x = a
            while b - x > 0.01:
                ln = min(b - x, random.uniform(1.7, 2.5))
                if b - x - ln < 0.5:
                    ln = b - x
                dz = random.uniform(-0.004, 0.004)
                rbox("clap_front", (ln - 0.008, 0.045, ROW_H - ROW_GAP), (x + ln / 2, y_plane + dz, z + ROW_H / 2),
                     M["wall"] if (idx + int(x * 3)) % 5 else M["wall_alt"], bevel=0.011, uv_scale=0.58)
                x += ln
        z += ROW_H
        idx += 1


def clap_rows_side(x_plane, holes_yz, outward):
    z = BASE + 0.015
    idx = 0
    while z + ROW_H <= 2.90:
        holes = []
        for cy, cw, z0, z1 in holes_yz:
            if z < z1 + 0.03 and z + ROW_H > z0 - 0.03:
                holes.append((cy - cw / 2 - 0.05, cy + cw / 2 + 0.05))
        for a, b in split_intervals(-HY - 0.02, HY + 0.02, holes):
            x = a
            while b - x > 0.01:
                ln = min(b - x, random.uniform(1.5, 2.4))
                if b - x - ln < 0.45:
                    ln = b - x
                dz = random.uniform(-0.004, 0.004)
                rbox("clap_side", (0.045, ln - 0.009, ROW_H - ROW_GAP), (x_plane + dz, x + ln / 2, z + ROW_H / 2),
                     M["wall"] if (idx + int(x * 3)) % 5 else M["wall_alt"], bevel=0.011, uv_scale=0.58)
                x += ln
        z += ROW_H
        idx += 1


clap_rows_front(-HY - 0.035)
clap_rows_front(HY + 0.035)  # rear wall cladding
clap_rows_side(HX + 0.035, SIDE_WIN, 1)
clap_rows_side(-HX - 0.035, SIDE_WIN, -1)

# corner posts + horizontal belt beams
for sx in (-1, 1):
    for sy in (-1, 1):
        rbox("corner_post", (0.19, 0.19, WALL_TOP - BASE + 0.06), (sx * (HX - 0.025), sy * (HY - 0.025), (WALL_TOP + BASE) / 2),
             M["trim"], bevel=0.022, uv_scale=0.6)
# top wall plate beams
for sy in (-1, 1):
    rbox("plate_frontback", (W + 0.24, 0.18, 0.17), (0, sy * (HY + 0.01), WALL_TOP - 0.035), M["trim"], bevel=0.02, uv_scale=0.6)
for sx in (-1, 1):
    rbox("plate_side", (0.18, D + 0.20, 0.17), (sx * (HX + 0.01), 0, WALL_TOP - 0.035), M["trim"], bevel=0.02, uv_scale=0.6)
# base band
for sy in (-1, 1):
    rbox("baseband_fb", (W + 0.16, 0.10, 0.14), (0, sy * (HY + 0.035), BASE + 0.07), M["trim"], bevel=0.018, uv_scale=0.6)
for sx in (-1, 1):
    rbox("baseband_side", (0.10, D + 0.08, 0.14), (sx * (HX + 0.035), 0, BASE + 0.07), M["trim"], bevel=0.018, uv_scale=0.6)

# ---------------------------------------------------------------- front windows + side windows
def window_front(cx, cw, z0, z1, glow=True, shutters=True, flowers=True):
    cz = (z0 + z1) / 2
    ch = z1 - z0
    yf = -HY - 0.075
    # casing
    rbox("win_sill", (cw + 0.30, 0.20, 0.085), (cx, yf - 0.035, z0 - 0.035), M["trim"], bevel=0.02, uv_scale=0.65)
    rbox("win_head", (cw + 0.26, 0.14, 0.10), (cx, yf - 0.01, z1 + 0.035), M["trim"], bevel=0.02, uv_scale=0.65)
    for s in (-1, 1):
        rbox("win_jamb", (0.085, 0.11, ch + 0.10), (cx + s * (cw / 2 + 0.02), yf - 0.005, cz), M["trim"], bevel=0.018, uv_scale=0.65)
    rbox("win_glass", (cw - 0.03, 0.028, ch - 0.03), (cx, yf + 0.018, cz), M["glass_warm"] if glow else M["glass_dark"])
    # mullions: 2 x 3 panes
    rbox("win_mull_v", (0.042, 0.065, ch), (cx, yf - 0.028, cz), M["trim"], bevel=0.01, uv_scale=0.65)
    for k in (1, 2):
        zz = z0 + ch * k / 3
        rbox("win_mull_h", (cw, 0.06, 0.04), (cx, yf - 0.028, zz), M["trim"], bevel=0.008, uv_scale=0.65)
    # slight glow spill frame behind (LED strip look)
    rbox("win_ledstrip", (cw - 0.12, 0.02, 0.022), (cx, yf - 0.045, z0 + 0.015), M["led_amber"])
    if shutters:
        for s in (-1, 1):
            sx = cx + s * (cw / 2 + 0.255)
            rbox("shutter", (0.28, 0.045, ch + 0.10), (sx, yf - 0.035, cz), M["shutter"], bevel=0.012, uv_scale=0.7)
            for zz in (z0 + 0.12, cz, z1 - 0.12):
                rbox("shutter_batten", (0.27, 0.032, 0.055), (sx, yf - 0.065, zz), M["trim"], bevel=0.008, uv_scale=0.65)
    if flowers:
        rbox("flowerbox", (cw + 0.12, 0.23, 0.20), (cx, yf - 0.165, z0 - 0.145), M["trim"], bevel=0.02, uv_scale=0.65)
        rbox("flowerbox_soil", (cw + 0.04, 0.18, 0.035), (cx, yf - 0.165, z0 - 0.035), M["stone_dark"])
        n = 7
        for i in range(n):
            fx = cx - cw / 2 + 0.08 + i * (cw - 0.16) / (n - 1)
            sphere("shrub", 0.105 + random.uniform(-0.02, 0.02), (fx + random.uniform(-0.03, 0.03), yf - 0.17 + random.uniform(-0.025, 0.025), z0 - 0.015),
                   M["shrub"], 12, 7, (1.0, 1.0, 0.8))
            if i % 2 == 0:
                sphere("flower", 0.042, (fx + 0.03, yf - 0.205, z0 + 0.055 + random.uniform(-0.02, 0.02)), M["flower"] if i % 4 else M["flower_y"], 10, 6)


def window_side(side, cy, cw, z0, z1, glow=True):
    cz = (z0 + z1) / 2
    ch = z1 - z0
    xf = side * (HX + 0.075)
    rbox("winS_sill", (0.20, cw + 0.30, 0.085), (xf + side * 0.035, cy, z0 - 0.035), M["trim"], bevel=0.02, uv_scale=0.65)
    rbox("winS_head", (0.14, cw + 0.26, 0.10), (xf + side * 0.01, cy, z1 + 0.035), M["trim"], bevel=0.02, uv_scale=0.65)
    for s in (-1, 1):
        rbox("winS_jamb", (0.11, 0.085, ch + 0.10), (xf + side * 0.005, cy + s * (cw / 2 + 0.02), cz), M["trim"], bevel=0.018, uv_scale=0.65)
    rbox("winS_glass", (0.028, cw - 0.03, ch - 0.03), (xf - side * 0.018, cy, cz), M["glass_warm"] if glow else M["glass_dark"])
    rbox("winS_mull_v", (0.065, 0.042, ch), (xf + side * 0.028, cy, cz), M["trim"], bevel=0.01, uv_scale=0.65)
    for k in (1, 2):
        rbox("winS_mull_h", (0.06, cw, 0.04), (xf + side * 0.028, cy, z0 + ch * k / 3), M["trim"], bevel=0.008, uv_scale=0.65)
    rbox("winS_ledstrip", (0.02, cw - 0.12, 0.022), (xf + side * 0.045, cy, z0 + 0.015), M["led_amber"])
    for s in (-1, 1):
        sy = cy + s * (cw / 2 + 0.255)
        rbox("shutterS", (0.045, 0.28, ch + 0.10), (xf + side * 0.035, sy, cz), M["shutter"], bevel=0.012, uv_scale=0.7)
        for zz in (z0 + 0.12, cz, z1 - 0.12):
            rbox("shutterS_batten", (0.032, 0.27, 0.055), (xf + side * 0.065, sy, zz), M["trim"], bevel=0.008, uv_scale=0.65)


for cx, cw, z0, z1 in FRONT_WIN:
    window_front(cx, cw, z0, z1, True, True, True)
for cy, cw, z0, z1 in SIDE_WIN:
    window_side(1, cy, cw, z0, z1, True)
    window_side(-1, cy + 0.25, 0.78, 1.12, 1.92, False)  # a cool/dark side window on the other side

# ---------------------------------------------------------------- front door assembly
# casing
for s in (-1, 1):
    rbox("door_jamb", (0.13, 0.22, DOOR_TOP - BASE + 0.08), (s * (DOOR_HW + 0.055), -HY - 0.055, (DOOR_TOP + BASE) / 2), M["trim"], bevel=0.024, uv_scale=0.65)
rbox("door_lintel", (DOOR_HW * 2 + 0.40, 0.26, 0.19), (0, -HY - 0.075, DOOR_TOP + 0.05), M["trim"], bevel=0.028, uv_scale=0.65)
rbox("door_threshold", (DOOR_HW * 2 + 0.12, 0.24, 0.055), (0, -HY - 0.01, BASE + 0.03), M["stone_dark"], bevel=0.015, uv_scale=0.6)
rbox("door_casing_top_led", (DOOR_HW * 2 - 0.05, 0.03, 0.035), (0, -HY - 0.215, DOOR_TOP - 0.035), M["led_amber"])


def door_leaf(x_center, z_center, hinge_x, open_angle_deg=0.0, planks=4, width=0.62, height=1.84, handle_side=-1):
    """Build a framed plank door, optionally swung open around a vertical hinge."""
    piv = Vector((hinge_x, -HY - 0.085, 0.0))
    ang = math.radians(open_angle_deg)

    def place(local_loc, local_rot):
        v = Euler((0, 0, ang), 'XYZ').to_matrix() @ Vector((local_loc[0] - piv.x, 0, 0))
        loc = (piv.x + v.x, piv.y, local_loc[2])
        rot = (local_rot[0], local_rot[1], local_rot[2] + ang)
        return loc, rot

    gap = 0.012
    pw = (width - gap * (planks - 1)) / planks
    x0 = x_center - width / 2
    for i in range(planks):
        lx = x0 + pw / 2 + i * (pw + gap)
        loc, rot = place((lx, -HY - 0.085, z_center), (0, 0, 0))
        rbox("door_plank", (pw, 0.055, height), loc, M["door"] if i % 2 else M["wall_alt"], rot=rot, bevel=0.012, uv_scale=0.7)
    for zz in (z_center - height / 2 + 0.22, z_center, z_center + height / 2 - 0.22):
        loc, rot = place((x_center, -HY - 0.122, zz), (0, 0, 0))
        rbox("door_batten", (width + 0.025, 0.04, 0.115), loc, M["trim"], rot=rot, bevel=0.012, uv_scale=0.7)
    # diagonal brace
    dlen = math.hypot(width - 0.16, 1.05)
    dang = math.atan2(1.05, width - 0.16)
    loc, rot = place((x_center, -HY - 0.122, z_center), (0, -dang, 0))
    rbox("door_brace", (dlen, 0.035, 0.095), loc, M["trim"], rot=rot, bevel=0.01, uv_scale=0.7)
    # iron strap hinges
    hx = x_center + (handle_side * -1) * (width / 2 - 0.02)
    for zz in (z_center - height / 2 + 0.30, z_center + height / 2 - 0.30):
        loc, rot = place((hx + (-handle_side) * 0.07, -HY - 0.155, zz), (0, 0, 0))
        rbox("hinge_strap", (0.30, 0.028, 0.075), loc, M["iron"], rot=rot, bevel=0.008)
    # ring pull / handle
    hx2 = x_center + handle_side * (width / 2 - 0.13)
    loc, rot = place((hx2, -HY - 0.175, z_center - 0.05), (0, 0, 0))
    cyl("door_pull", 0.055, 0.032, (loc[0], loc[1], loc[2]), M["iron"], rot=(math.pi / 2, 0, ang), segments=18)
    for zz in (z_center + 0.0, z_center - 0.1):
        loc, rot = place((hx2, -HY - 0.16, zz), (0, 0, 0))
        rbox("door_pull_post", (0.035, 0.05, 0.06), loc, M["iron"], rot=rot, bevel=0.008)
    return


# left leaf closed, right leaf swung out ~112 deg to invite the eye inside
door_leaf(-0.335, BASE + 0.955, hinge_x=-0.665, open_angle_deg=0.0, planks=4, width=0.63, height=1.86, handle_side=1)
door_leaf(0.335, BASE + 0.955, hinge_x=0.67, open_angle_deg=112.0, planks=4, width=0.63, height=1.86, handle_side=1)

# ---------------------------------------------------------------- porch posts, beam, railings
PORCH_Y = -HY - 0.52
for sx in (-1, 1):
    rbox("porch_post", (0.16, 0.16, 2.64), (sx * 1.96, PORCH_Y, BASE + 1.30), M["trim"], bevel=0.024, uv_scale=0.65)
    rbox("porch_post_base", (0.25, 0.25, 0.16), (sx * 1.96, PORCH_Y, BASE + 0.07), M["stone_dark"], bevel=0.025, uv_scale=0.6)
    # ornamental knee braces
    for sgn in (-1, 1):
        rbox("knee_brace", (0.09, 0.09, 0.62), (sx * 1.96 - sgn * 0.19, PORCH_Y, 2.64), M["trim"], rot=(0, sgn * 0.72, 0), bevel=0.015, uv_scale=0.65)
rbox("porch_beam", (W + 0.10, 0.17, 0.19), (0, PORCH_Y, 2.93), M["trim"], bevel=0.024, uv_scale=0.65)
for sx in (-1, 1):
    rbox("porch_beam_ledge", (W / 2 - 0.02, 0.12, 0.07), (sx * (W / 4 + 0.03), PORCH_Y - 0.10, 2.82), M["trim"], bevel=0.018, uv_scale=0.65)

# railings left/right of steps
for sx in (-1, 1):
    x_in, x_out = sx * 0.96, sx * 1.92
    for px in (x_in, x_out):
        rbox("rail_post", (0.10, 0.10, 0.95), (px, PORCH_Y - 0.05, BASE + 0.46), M["trim"], bevel=0.018, uv_scale=0.65)
    rbox("rail_top", (abs(x_out - x_in), 0.085, 0.085), ((x_in + x_out) / 2, PORCH_Y - 0.05, BASE + 0.91), M["trim"], bevel=0.022, uv_scale=0.65)
    rbox("rail_bottom", (abs(x_out - x_in), 0.06, 0.06), ((x_in + x_out) / 2, PORCH_Y - 0.05, BASE + 0.24), M["trim"], bevel=0.014, uv_scale=0.65)
    for i in range(6):
        bx = x_in + (x_out - x_in) * (i + 0.5) / 6
        rbox("baluster", (0.045, 0.045, 0.62), (bx, PORCH_Y - 0.05, BASE + 0.57), M["trim"], bevel=0.01, uv_scale=0.7)
# doormat
rbox("doormat", (1.10, 0.52, 0.028), (0, -HY - 0.27, BASE + 0.02), M["cloth_dark"], bevel=0.01, uv_scale=0.6)
rbox("doormat_border", (1.16, 0.58, 0.018), (0, -HY - 0.27, BASE + 0.012), M["trim"], bevel=0.008, uv_scale=0.6)

# ---------------------------------------------------------------- roof structure
def roof_point(side, s, y, offset=0.0):
    """Point on a roof slope. side=-1 left, +1 right. s = from eave(0) to ridge(SLOPE)."""
    # left slope rises towards +X, right slope rises towards -X
    x = side * (RUN - (s / SLOPE) * RUN)
    z = EAVE_Z + (s / SLOPE) * RISE
    # normal pointing up/outward
    nx, nz = side * RISE / SLOPE, RUN / SLOPE
    return Vector((x + nx * offset, ROOF_Y + y, z + nz * offset))


for side in (-1, 1):
    theta = -ANG if side < 0 else ANG
    c = roof_point(side, SLOPE * 0.5, 0, 0.035)
    rbox("roof_slab", (SLOPE + 0.12, ROOF_LEN, 0.11), (c.x, c.y, c.z), M["roof"], rot=(0, theta, 0), bevel=0.02, uv_scale=0.6)
    # shingle rows (real overlapping tabs for silhouette + shadow lines)
    rows = 12
    cols = 14
    tab_w = ROOF_LEN / cols
    for r in range(rows):
        s0 = 0.03 + r * (SLOPE - 0.18) / (rows - 1) + 0.13
        for col in range(cols):
            yy = -ROOF_LEN / 2 + (col + 0.5) * tab_w + random.uniform(-0.018, 0.018)
            p = roof_point(side, min(s0, SLOPE - 0.08), yy, 0.112 + (r % 2) * 0.006)
            rbox("shingle", (0.315, tab_w - 0.018 + random.uniform(-0.012, 0.012), 0.034), (p.x, p.y, p.z),
                 M["roof"], rot=(random.uniform(-0.025, 0.025), theta + random.uniform(-0.025, 0.025), random.uniform(-0.02, 0.02)),
                 bevel=0.012, uv_scale=0.62, uv_off=(random.uniform(0, 1), random.uniform(0, 1)))
    # eave fascia
    f = roof_point(side, -0.02, 0, -0.06)
    rbox("fascia", (0.095, ROOF_LEN + 0.04, 0.22), (side * (EAVE_X + 0.015), 0, EAVE_Z - 0.045), M["trim"], bevel=0.02, uv_scale=0.62)
    # rafter tails
    for i in range(8):
        yy = -ROOF_LEN / 2 + 0.26 + i * (ROOF_LEN - 0.52) / 7
        p = roof_point(side, 0.24, yy, -0.085)
        rbox("rafter_tail", (0.56, 0.085, 0.12), (p.x, p.y, p.z), M["trim"], rot=(0, theta, 0), bevel=0.016, uv_scale=0.64)
    # barge boards (both gable ends)
    for yy in (-ROOF_LEN / 2 + 0.015, ROOF_LEN / 2 - 0.015):
        p = roof_point(side, SLOPE * 0.5, yy, -0.055)
        rbox("bargeboard", (SLOPE + 0.10, 0.075, 0.18), (p.x, p.y, p.z), M["trim"], rot=(0, theta, 0), bevel=0.016, uv_scale=0.64)

# ridge cap
rbox("ridge_beam", (0.30, ROOF_LEN + 0.06, 0.095), (0, 0, PEAK_Z + 0.095), M["trim"], bevel=0.022, uv_scale=0.62)
cyl("ridge_log", 0.085, ROOF_LEN + 0.08, (0, 0, PEAK_Z + 0.165), M["roof"], rot=(math.pi / 2, 0, 0), segments=18, uv_scale=0.62)
for sx in (-1, 1):  # angled ridge cap boards
    rbox("ridge_cap", (0.36, ROOF_LEN + 0.04, 0.045), (sx * 0.11, 0, PEAK_Z + 0.105), M["roof"], rot=(0, sx * ANG * 0.72, 0), bevel=0.012, uv_scale=0.62)

# ---------------------------------------------------------------- gables
GABLE_BASE = WALL_TOP - 0.01
GABLE_PEAK = PEAK_Z - 0.10
for sy, y_plane in ((-1, -HY - 0.035), (1, HY + 0.035)):
    prism("gable_core", [(-HX, GABLE_BASE), (HX, GABLE_BASE), (0, GABLE_PEAK)], y_plane - 0.045, y_plane + 0.045, M["wall_alt"])
    # vertical battens clipped to the gable triangle
    n = 17
    for i in range(n):
        bx = -HX + 0.13 + i * (W - 0.26) / (n - 1)
        top = GABLE_BASE + (1 - abs(bx) / HX) * (GABLE_PEAK - GABLE_BASE) - 0.07
        h = top - GABLE_BASE - 0.01
        if h < 0.09:
            continue
        rbox("gable_batten", (0.105, 0.045, h), (bx, y_plane + sy * 0.055, GABLE_BASE + 0.01 + h / 2), M["wall"], bevel=0.012, uv_scale=0.6)
    # round attic louver / warm light
    vx = 0.0
    vz = GABLE_BASE + 0.44
    cyl("attic_ring", 0.235, 0.07, (vx, y_plane + sy * 0.085, vz), M["trim"], rot=(math.pi / 2, 0, 0), segments=28, uv_scale=0.65)
    cyl("attic_light", 0.175, 0.035, (vx, y_plane + sy * 0.125, vz), M["glass_warm"], rot=(math.pi / 2, 0, 0), segments=28)
    rbox("attic_mull_v", (0.035, 0.04, 0.36), (vx, y_plane + sy * 0.15, vz), M["trim"], bevel=0.008)
    rbox("attic_mull_h", (0.36, 0.04, 0.035), (vx, y_plane + sy * 0.15, vz), M["trim"], bevel=0.008)

# ---------------------------------------------------------------- chimney
rbox("chimney_body", (0.58, 0.58, 1.55), (1.48, 0.95, 3.72), M["stone"], bevel=0.04, uv_scale=0.5)
rbox("chimney_cap", (0.72, 0.72, 0.11), (1.48, 0.95, 4.52), M["stone_dark"], bevel=0.03, uv_scale=0.5)
rbox("chimney_flue", (0.34, 0.34, 0.20), (1.48, 0.95, 4.65), M["soot"], bevel=0.03, uv_scale=0.5)
for i in range(3):
    rbox("chimney_stone", (0.30 + random.uniform(-0.04, 0.05), 0.12, 0.17), (1.48 + (-0.17 + i * 0.17), 0.95 - 0.31, 3.30 + (i % 2) * 0.2), M["stone_dark"], bevel=0.025, uv_scale=0.5)

# ---------------------------------------------------------------- interior
rbox("interior_floor", (W - 0.12, D - 0.10, 0.055), (0, 0, BASE + 0.005), M["floor"], uv_scale=0.85)
rbox("interior_ceiling", (W - 0.12, D - 0.10, 0.055), (0, 0, WALL_TOP - 0.035), M["trim"], uv_scale=0.55)
for i in range(4):
    yy = -1.35 + i * 0.9
    rbox("ceiling_beam", (W - 0.16, 0.13, 0.17), (0, yy, WALL_TOP - 0.14), M["trim"], bevel=0.02, uv_scale=0.6)

# bar counter along the rear wall
rbox("bar_base", (3.05, 0.50, 0.86), (0, 1.52, BASE + 0.46), M["trim"], bevel=0.022, uv_scale=0.6)
rbox("bar_top", (3.25, 0.64, 0.075), (0, 1.48, BASE + 0.925), M["door"], bevel=0.025, uv_scale=0.75)
rbox("bar_front_panel", (2.95, 0.05, 0.72), (0, 1.25, BASE + 0.48), M["wall_alt"], bevel=0.015, uv_scale=0.65)
for i in range(5):
    rbox("bar_stile", (0.07, 0.035, 0.78), (-1.35 + i * 0.675, 1.215, BASE + 0.48), M["trim"], bevel=0.012, uv_scale=0.6)

# back shelves + bottles + mugs
for i, zz in enumerate((1.48, 1.83, 2.18)):
    rbox("shelf", (2.85, 0.30, 0.055), (0, HY - 0.20, zz), M["trim"], bevel=0.015, uv_scale=0.62)
    for s in (-1, 1):
        rbox("shelf_bracket", (0.06, 0.24, 0.22), (s * 1.15, HY - 0.19, zz - 0.14), M["iron"], bevel=0.01)
    for k in range(11):
        bx = -1.22 + k * 0.245 + random.uniform(-0.03, 0.03)
        if (i + k) % 3 == 0:
            # mug
            cyl("mug", 0.052, 0.115, (bx, HY - 0.20, zz + 0.085), M["ceramic"], segments=14, bevel=0.008)
        elif (i + k) % 3 == 1:
            # bottle
            bm_mat = M["bottle_green"] if k % 2 else M["bottle_amber"]
            cyl("bottle", 0.048, 0.19, (bx, HY - 0.20, zz + 0.125), bm_mat, segments=12)
            cyl("bottle_neck", 0.022, 0.10, (bx, HY - 0.20, zz + 0.265), bm_mat, segments=10)
        else:
            rbox("small_box", (0.19, 0.15, 0.14), (bx, HY - 0.20, zz + 0.10), M["wall_alt"] if k % 2 else M["door"], bevel=0.02, uv_scale=0.8)

# LED info screen above shelves
rbox("interior_screen_frame", (2.15, 0.08, 0.42), (0, HY - 0.12, 2.53), M["iron"], bevel=0.02)
rbox("interior_screen", (1.98, 0.035, 0.29), (0, HY - 0.17, 2.53), M["led_cyan"])
for i in range(7):
    rbox("screen_bar", (0.11 + (i % 3) * 0.05, 0.02, 0.05), (-0.78 + i * 0.26, HY - 0.195, 2.47 + (i % 2) * 0.07), M["led_amber"] if i % 3 == 0 else M["glass_dark"])

# round table + two wooden chairs inside
TX, TY = -0.55, 0.45
cyl("table_leg", 0.075, 0.70, (TX, TY, BASE + 0.37), M["iron"], segments=16)
cyl("table_foot", 0.30, 0.055, (TX, TY, BASE + 0.055), M["iron"], segments=24, bevel=0.012)
cyl("table_top", 0.56, 0.07, (TX, TY, BASE + 0.76), M["door"], segments=36, bevel=0.022, uv_scale=0.75)
for k in range(5):
    ang = k * math.tau / 5
    rbox("table_plank", (0.115, 1.08, 0.012), (TX + 0.0, TY, BASE + 0.798), M["trim"], rot=(0, 0, ang), bevel=0.006, uv_scale=0.75)
# cups / tablet on table
cyl("table_mug_a", 0.052, 0.11, (TX + 0.20, TY - 0.16, BASE + 0.86), M["ceramic"], segments=16, bevel=0.008)
cyl("table_mug_b", 0.052, 0.11, (TX - 0.24, TY + 0.12, BASE + 0.86), M["led_red"], segments=16, bevel=0.008)
rbox("table_tablet", (0.30, 0.21, 0.018), (TX - 0.05, TY - 0.22, BASE + 0.812), M["iron"], rot=(0, 0, 0.28), bevel=0.008)
rbox("table_tablet_screen", (0.26, 0.17, 0.008), (TX - 0.05, TY - 0.22, BASE + 0.827), M["glass_cool"], rot=(0, 0, 0.28))


def wood_chair(cx, cy, yaw):
    ca, sa = math.cos(yaw), math.sin(yaw)
    def tr(lx, ly, lz):
        return (cx + lx * ca - ly * sa, cy + lx * sa + ly * ca, BASE + 0.01 + lz)
    rbox("wc_seat", (0.44, 0.42, 0.055), tr(0, 0, 0.45), M["door"], rot=(0, 0, yaw), bevel=0.02, uv_scale=0.8)
    rbox("wc_back", (0.44, 0.045, 0.48), tr(0, 0.20, 0.77), M["door"], rot=(0, 0, yaw), bevel=0.02, uv_scale=0.8)
    for sx in (-0.19, 0.19):
        for sy in (-0.17, 0.17):
            rbox("wc_leg", (0.05, 0.05, 0.45), tr(sx, sy, 0.225), M["trim"], rot=(0, 0, yaw), bevel=0.012, uv_scale=0.8)
        rbox("wc_backpost", (0.055, 0.055, 0.56), tr(sx, 0.20, 0.72), M["trim"], rot=(0, 0, yaw), bevel=0.012, uv_scale=0.8)
    rbox("wc_stretcher", (0.38, 0.04, 0.045), tr(0, 0, 0.20), M["trim"], rot=(0, 0, yaw), bevel=0.01, uv_scale=0.8)


wood_chair(TX - 0.82, TY - 0.22, -0.9)
wood_chair(TX + 0.24, TY + 0.65, 2.1)

# pendant lamps with warm bulbs
for (px, py, drop) in ((-0.85, -0.45, 0.74), (0.85, 0.20, 0.62)):
    cyl("pendant_rod", 0.017, drop, (px, py, WALL_TOP - 0.10 - drop / 2), M["iron"], segments=10)
    cyl("pendant_shade", 0.21, 0.17, (px, py, WALL_TOP - 0.10 - drop - 0.06), M["iron"], segments=24, r2=0.075, uv_scale=0.6)
    sphere("pendant_bulb", 0.075, (px, py, WALL_TOP - 0.10 - drop - 0.155), M["led_amber"], 16, 10, (1, 1, 1.1))

# interior stage-light fixtures (actual beams are added by Godot at the same spots)
for fx in (-1.35, 1.35):
    cyl("fixture_yoke", 0.13, 0.10, (fx, -0.92, 2.55), M["iron"], rot=(0, 0, 0), segments=16)
    cyl("fixture_body", 0.105, 0.30, (fx, -1.03, 2.41), M["iron"], rot=(math.radians(55), 0, 0), segments=18)
    cyl("fixture_lens", 0.086, 0.035, (fx, -1.14, 2.31), M["led_amber"], rot=(math.radians(55), 0, 0), segments=18)

# ---------------------------------------------------------------- exterior decor: lanterns, sign, barrels, crate, firewood
def wall_lantern(x, z):
    y = -HY - 0.16
    rbox("lantern_plate", (0.10, 0.035, 0.26), (x, -HY - 0.065, z + 0.14), M["iron"], bevel=0.012)
    rbox("lantern_arm", (0.045, 0.24, 0.045), (x, y + 0.035, z + 0.25), M["iron"], bevel=0.01)
    rbox("lantern_glass", (0.15, 0.15, 0.22), (x, y - 0.04, z + 0.08), M["led_amber"], bevel=0.025)
    rbox("lantern_top", (0.21, 0.21, 0.045), (x, y - 0.04, z + 0.215), M["iron"], bevel=0.012)
    rbox("lantern_base", (0.20, 0.20, 0.04), (x, y - 0.04, z - 0.05), M["iron"], bevel=0.012)
    for sx in (-1, 1):
        for sy in (-1, 1):
            rbox("lantern_bar", (0.022, 0.022, 0.23), (x + sx * 0.075, y - 0.04 + sy * 0.075, z + 0.08), M["iron"], bevel=0.006)


wall_lantern(-1.02, 2.06)
wall_lantern(1.02, 2.06)

# hanging sign on the porch beam (blank dark plate, brass frame; text drawn in Godot as Label3D)
SIGN_Y = PORCH_Y - 0.12
SIGN_Z = 2.42
for sx in (-0.72, 0.72):
    cyl("sign_chain", 0.012, 0.22, (sx, SIGN_Y, 2.73), M["iron"], segments=8)
rbox("sign_plate", (1.84, 0.075, 0.46), (0, SIGN_Y, SIGN_Z), M["sign"], bevel=0.045, uv_scale=0.6)
rbox("sign_frame_top", (1.90, 0.045, 0.045), (0, SIGN_Y - 0.04, SIGN_Z + 0.235), M["gold"], bevel=0.018)
rbox("sign_frame_bottom", (1.90, 0.045, 0.045), (0, SIGN_Y - 0.04, SIGN_Z - 0.235), M["gold"], bevel=0.018)
for sx in (-0.93, 0.93):
    rbox("sign_frame_side", (0.045, 0.045, 0.48), (sx, SIGN_Y - 0.04, SIGN_Z), M["gold"], bevel=0.018)

# barrel + crate + flower pots on porch
cyl("barrel", 0.27, 0.62, (1.52, -HY - 0.29, BASE + 0.31), M["door"], segments=22, bevel=0.03, uv_scale=0.8)
for zz in (BASE + 0.10, BASE + 0.52):
    cyl("barrel_hoop", 0.278, 0.055, (1.52, -HY - 0.29, zz), M["iron"], segments=22)
rbox("crate", (0.58, 0.50, 0.50), (-1.50, -HY - 0.28, BASE + 0.25), M["wall_alt"], rot=(0, 0, 0.12), bevel=0.03, uv_scale=0.75)
for sx in (-0.25, 0.25):
    rbox("crate_batten", (0.065, 0.53, 0.52), (-1.50 + sx, -HY - 0.28, BASE + 0.25), M["trim"], rot=(0, 0, 0.12), bevel=0.018, uv_scale=0.7)
# firewood stacked along the left side wall, log ends facing the stage
# (re-lay firewood along X: ends visible from stage)
# remove last batch not possible; add proper pile instead
for row in range(3):
    for i in range(6):
        lx = -HX - 0.38
        ly = -0.55 + i * 0.19 + (0.09 if row % 2 else 0)
        lz = 0.14 + row * 0.19
        cyl("firelog", 0.088, 0.62, (lx, ly, lz), M["door"] if (i + row) % 3 else M["trim"], rot=(0, 0, math.pi / 2), segments=10, uv_scale=0.8)

# ---------------------------------------------------------------- join + export
for ob in bpy.context.selected_objects:
    ob.select_set(False)
root = PARTS[0]
for p in PARTS[1:]:
    p.select_set(True)
root.select_set(True)
bpy.context.view_layer.objects.active = root
bpy.ops.object.join()
cabin = bpy.context.view_layer.objects.active
cabin.name = "HQ_Cabin"
cabin.data.name = "HQ_Cabin_Mesh"

# report
mesh = cabin.data
tri_count = sum(len(p.vertices) - 2 for p in mesh.polygons)
print("[cabin] objects joined=%d verts=%d polys=%d tris=%d materials=%d dims=%s" % (
    len(PARTS), len(mesh.vertices), len(mesh.polygons), tri_count, len(cabin.material_slots),
    tuple(round(v, 3) for v in cabin.dimensions)))

# make sure export sees all materials' textures packed (GLB embeds automatically)
bpy.ops.export_scene.gltf(
    filepath=out_glb,
    export_format='GLB',
    use_selection=True,
    export_apply=True,
    export_yup=True,
    export_texcoords=True,
    export_normals=True,
    export_tangents=False,
    export_materials='EXPORT',
    export_image_format='AUTO',
)
print("[cabin] exported ->", out_glb, os.path.getsize(out_glb), "bytes")
