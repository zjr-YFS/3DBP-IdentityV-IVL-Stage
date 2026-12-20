# 3DBP Studio —— 场馆桌面程序

一个能直接双击运行的 WPF 桌面程序：左边是机位/图层/演出控制，右边是 RFS 电竞馆的实时 3D 画面。
**不依赖 Godot、不依赖任何 NuGet 包**，只用 .NET 10 + WPF 自带的 Media3D（GPU 加速）。

顺便它也是 neo-bpsys-wpf 插件的验证台：`plugin/StageHost.cs`（HwndHost 嵌入）和
`plugin/StageClient.cs`（IPC）就是这里直接链接进来的同一份代码。

---

## 跑起来

```bash
cd 3dbp/app
dotnet build -c Release
bin\Release\net10.0-windows\ThreeDbpStudio.exe
```

需要 .NET 10 SDK（本机在 `D:\DevEnv\dotnet`，没进 PATH 的话用完整路径调）。

窗口打开会自动载入 `assets/rfs_stage_shell.glb`（烘焙版，推荐）；
如果只有 `assets/rfs_arena.glb`（未烘焙版），也能看，但材质会偏平——见下面「贴图」一节。

## 界面

| 区域 | 能做什么 |
|---|---|
| 场景资产 | 载入任意 .glb、重新载入、换文件 |
| Godot 引擎 | 把 `stage/3dbp-stage.exe` 嵌进右侧舞台区（没有就继续用 Media3D） |
| 机位预设 | 27 个机位，全部来自 Blender 里那 27 台相机；标 FINAL 的是正式机位 |
| BP 演出联动 | 点「选人/禁用/展示/结算」直接切到对应机位，并同步给 Godot（若已连接） |
| 预览亮度 | 缩放环境光与补光（对**未烘焙**资产有效） |
| 图层可见性 | 按分组开关：观众席 / 看台 1-3 / 舞台区 / 屋顶桁架 / LED 像素 / 角色 … |
| 场景统计 | 三角面、顶点、节点/材质、贴图覆盖、载入耗时 |

操作：**左键旋转 · 滚轮推拉 · 右键平移**；`1-9` 切机位、`空格` 全景取景、`F11` 全屏、`+/-` 调亮度。

## 命令行自检（无人值守截图）

```bash
ThreeDbpStudio.exe --shot <glb路径> <输出png> [机位名|frame]
# 会在同目录写 <png>.log，含三角面/材质/贴图数/包围盒/相机朝向
```

---

## 贴图：为什么之前"丢了"

不是加载器的问题。原来那个 `scene_export_v4_tuned.glb`（52MB）里——
**48 个材质只有 9 个带 baseColorTexture**。

原因在 Blender 侧：场馆里 114 个材质有 56 个用 `Mix Shader + Transparent BSDF` 拼玻璃/
灯带/发光，还有一堆 `TEX_NOISE` 程序化噪波。glTF 规范里没有 Mix Shader，也不支持程序化
纹理，导出时只能退化成纯色 —— 看起来就是"贴图没了"。

**根治办法是烘焙**（`blender/bake_lightmap.py`）：

```
238 个网格 → 合并成 4 组（壳体 / 观众席 / 舞台 / 角色）
         → 每组重打 Lightmap UV → Cycles 烘 COMBINED（直接光+间接光+颜色+自发光）
         → 材质改成自发光节点 → 导出 GLB
```

产出 `assets/build/rfs_stage_shell.glb`（53.6MB，506,848 三角面，94 材质，4 张 2048² 光照图）。
结果：**贴图、灯光、阴影全部焊进 4 张贴图**，任何引擎打开都是 Blender 里的样子。

一个关键细节：`img.save()` 存的是线性值，会整体发暗；必须用 `img.save_render()`，
它才会过一遍场景的颜色管理（AgX + 曝光 +0.45）。这一条不做，烘出来永远是灰的。

## 已知限制（WPF Media3D 的边界）

- **没有 GI/IBL/PBR**：只有 Lambert 漫反射 + 环境光 + 自发光。所以未烘焙资产的观感会明显
  比 Blender 平；烘焙资产不受影响（光照已经在贴图里）。
- **没有泛光/HDR**：LED 屏只能靠压低自发光强度避免爆白。
- **单套 UV**：Media3D 每个网格只认一组纹理坐标，所以不能用"底色 × 光照图"两层叠加——
  这也是为什么烘焙走「固化成一张图」而不是「分离 lightmap」。
- 需要真正的实时重打光（换队色、调追光、动态雾），走 Godot 通道（`godot/` + `plugin/`）。
