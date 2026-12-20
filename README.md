# 3DBP —— 把《第五人格》IVL 赛事的 Ban/Pick 搬进实时 3D 电竞馆

> 面向 **《第五人格》IVL（Identity V League）** 职业联赛风格的**实时 3D 电竞馆舞台**（非官方社区项目）：
> 一个跑在 BP（Ban/Pick）选人流程里的 3D 舞台 —— Godot 4.8 实时渲染 + BP 插件同步选人 +
> 可独立运行的 WPF 桌面版（3DBP Studio）。在 BP 里选中 IVL 角色，他就走进场馆、打招呼、拉椅子入座、玩手机、戴耳麦。

![实时舞台](docs/godot_realtime.png)
![入座](docs/showcase/09_sit.png)

## 它能做什么

- **实时 3D 电竞馆舞台**（Godot 4.8 · Forward+/Vulkan）
  - 97 盏灯（其中 20 盏可动）实时灯光秀 + 体积雾 + 自动曝光；
  - 27 个机位 + 自动导播：入场／招呼／拉椅／入座／特写（orbit）／群像／全场大景，带事件驱动、抢占、防穿透避让、镜头间弧线过渡。
- **BP 联动**（WPF 插件 `plugin/`，宿主 neo-bpsys-wpf v3.2.7）
  - 每 700 ms 读取 BP 当前已选监管者/求生者，按工位**增量同步**：选一个进场一个，已入座的角色与椅子保持不动；
  - 插件 → 舞台走本机 TCP（127.0.0.1:45700，JSON 行协议）；**断线自动重连，重连后自动重推选人**——舞台冷启动慢或中途重启都不会丢人。
- **3D 人物**
  - 4 求生者 + 1 监管者：从入口走入 → 朝观众打招呼 → 拉椅子 → 入座（坐姿按真实椅面高度反算髋/膝角度）；
  - 入座后戴耳麦（过渡动画从头顶落下）、玩手机（横屏双手持机、前倾靠桌、拇指点按、手机宽度自适应双手间距）；手持手机时自动收起武器/道具；
  - 2 名 3D 真人教练（RFS / YFS）在场内走动指导（BFS 寻路 + 靠近选手时绕开椅子）；
  - 观众席 50% 真人拟真观众（338 人、随机男女、6 种衣服颜色、随机朝向微调）；
  - 骨骼姿态按「绝对朝向 + 未写旋转的骨骼继承父骨」解算，手指/裙摆/发束不穿模，游离配件/武器挂到最近主骨。
- **实时发光屏 / LED 地板**（`shaders/screen_show.gdshader` + `scripts/screen_show.gd`）
  - 全场大屏、选手席外屏、下方大屏条、40 个像素点阵、地板 LED、观众席灯带：6 种程序化动画（流光/波浪/频谱/渐变脉冲/科技扫描/跑马灯）；
  - 保留原有的 RFS × YFS 队标贴图并叠加动态；地板保留 RFS×YFS 标识同时做流动 LED。
- **材质与道具**：选手桌深黑碳纤维、金属框架深枪黑（运行时覆盖材质并去掉 clearcoat，解决强光下发白）；小木屋、桌面风扇、手机、耳麦等。
- **3DBP Studio**（`app/`）：独立的 WPF 桌面端，使用 WPF Media3D 渲染烘焙版场馆（`rfs_stage_shell.glb`），不依赖 Godot；27 机位 / BP 阶段切换 / 图层开关。

## 仓库结构

```
godot/                  Godot 4.8 实时舞台工程（主程序）
  scripts/              stage_bridge、char_actor、coach_actor、audience_crowd、camera_director、
                        venue_lights、screen_show、model_fit、desk_props、show_tour ...
  shaders/              screen_show.gdshader 等
  assets/               场馆 GLB、贴图、教练/观众人物模型（见 NOTICE.md 版权说明）
  project.godot         export_presets.cfg、scenes/Stage.tscn、_dev/ 调试脚本
plugin/                 BP（neo-bpsys-wpf）插件 C# 源码：StageHost(窗口嵌入)/StageClient(IPC)/
                        BpBridge(BP选人→舞台)/Stage3DWindow/CharViewerWindow/StageAutoShow
app/                    3DBP Studio —— 独立 WPF 桌面版（Media3D，C#）
character_viewer/       three.js 人物查看器页面（可选，配合插件的角色窗口）
blender/                场馆 GLB 导出 / 灯光烘焙脚本（Blender Python）
assets/                 标定数据与烘焙产物：cameras.json(27机位)、lights.json(97灯)、
                        lightmaps/、build/rfs_stage_shell.glb、stage_scene.json
docs/                   截图、showcase 演示视频、开发记录（早上看这里.md）
tools/                  fetch_characters.py（把角色模型拉取到 3DViewerIDV 模型目录）
verify/StageEmbedTest/  最小 WPF 窗口嵌入验证工程（与插件共用 StageHost.cs）
```

## 快速开始

### 环境要求

| 工具 | 版本 | 用途 |
|---|---|---|
| Windows | 10 1903+ / 11（64 位） | 运行环境 |
| [Godot](https://godotengine.org/) | **4.8 stable** | 跑 `godot/` 实时舞台（Vulkan 显卡） |
| [.NET SDK](https://dotnet.microsoft.com/download) | **10**（Windows Desktop） | 编译 `app/`、`plugin/`、`verify/` |
| neo-bpsys-wpf（BP 宿主） | v3.2.7 | 只有装 BP 插件时需要 |
| Blender | 3.6+ / 4.x | 只有重新烘焙场馆时才需要 |

图省事的顺序：**先跑 `app/`（3DBP Studio，纯 WPF，不需要 Godot）→ 再跑 `godot/` 实时舞台 → 最后装 BP 插件。**

### 1) 3DBP Studio（WPF 桌面版）

```bash
start.bat
# 等价于：
dotnet build app/ThreeDbpStudio.csproj -c Release && app\bin\Release\net10.0-windows\ThreeDbpStudio.exe
```
详见 [`app/README.md`](app/README.md)。

### 2) Godot 实时舞台

```bash
# 需要 Godot 4.8；start_godot.bat 会优先找 tools/godot/Godot_v4.8-stable_win64.exe 或 PATH
start_godot.bat
# 或
Godot_v4.8-stable_win64.exe --path godot
```
常用命令行参数（写在 `--` 之后，例如 `Godot...exe --path godot -- --auto-picks --quit-sim 30`）：

| 参数 | 说明 |
|---|---|
| `--auto-picks` / `--demo-picks` | 使用内置演示选人（4 求生 + 1 监管）自动入场 |
| `--no-coaches` | 不生成教练 |
| `--gain 0.012` / `--fog 0.006` / `--exposure 1.0` | 灯光增益 / 体积雾密度 / 曝光 |
| `--cam CAM_FinalWide` / `--director off` | 指定机位 / 关闭自动导播 |
| `--light-show off` | 关闭灯光秀 |
| `--timescale 1.0` | 全局速度 |
| `--shot out.png [帧数]` | 无人值守截图后退出 |
| `--quit-sim 秒` | 模拟 N 秒后退出（与 `--shot` 配合录制/自检） |

舞台运行中会监听 `127.0.0.1:45700`（被占用则 45701）的 JSON 行协议，可用 `godot/ipc_send.py` 或任意 TCP 客户端发指令：
`{"cmd":"picks","hunter":"厂长","survivors":["医生","园丁","律师","慈善家"],"model_root":"..."}`、
`camera`、`shot`、`debug`、`screenshot`、`light_show`、`light_gain`、`bpm`、`exposure`、`fog` 等。

### 3) 装进 BP（宿主插件 `plugin/`）

1. 装好 **neo-bpsys-wpf v3.2.7**（BP 宿主）与 **3DViewerIDV** 插件（角色模型目录）。
2. 拉取角色模型（可选，3DViewerIDV 已自带目录则跳过）：
   ```bash
   python tools/fetch_characters.py
   ```
3. 编译插件（把 `NEO_BPSYS_HOME` 指向宿主安装目录，即 `neo-bpsys-wpf.Core.dll` 所在处）：
   ```bash
   set NEO_BPSYS_HOME=E:/neo-bpsys-wpf
   dotnet build plugin/neo-bpsys-wpf.Stage3D.csproj -c Release
   ```
4. 部署到宿主：
   ```
   %APPDATA%\neo-bpsys-wpf\Plugins\top.plfjy.bpsys.Stage3D\
       manifest.yml  icon.png  neo-bpsys-wpf.Stage3D.dll  WebView2*.dll  runtimes\
   %APPDATA%\neo-bpsys-wpf\PluginConfigs\top.plfjy.bpsys.Stage3D\
       chars\                        ← character_viewer/ 的页面 + 本地 vendor（角色查看窗口用）
       stage\3dbp-stage.exe          ← Godot 导出的 Windows 程序
       stage\3dbp-stage.pck          ← Godot 导出的场景包
       stage\autoshow.flag           ← 存在则宿主启动后自动弹出「3DBP 舞台」窗口
   ```
5. 重新导出场景包（改了 `godot/` 之后；导出预设名 `Windows Desktop`）：
   ```bash
   Godot_v4.8-stable_win64_console.exe --headless --path godot --export-pack "Windows Desktop" stage_out/3dbp-stage.pck
   ```
   把 `3dbp-stage.pck` 复制到 `PluginConfigs\...\stage\`，重启 BP 生效（旧包注意备份）。
6. 启动 BP，在「前台管理」或自动弹出里打开「3DBP 舞台」，然后在 BP 里选人即可看到角色入场。

**关键坑**：插件自有窗口 `Stage3DWindow` / `CharViewerWindow` 必须 `AllowsTransparency = false` 且重写
`OnContentChanged` 跳过 `FrontedWindowBase` 的 Viewbox 包裹，否则嵌入的子 HWND 不显示；WebView2 需 `--no-sandbox`。

### 4) 烘焙与素材

- `blender/bake_lightmap.py`：把 Blender 场景的灯光/材质烘成光照贴图并导出 `rfs_stage_shell.glb`（需要原始 `.blend`，见脚本头注释）。
- `blender/build_cabin.py`、`export_scene_data.py`：小木屋建模、从场景导出机位/灯光 JSON。
- `tools/fetch_characters.py`：按 3DViewerIDV 的规则拉取 87 个角色模型（GLTF/GLB + 贴图）。

## 文档

- [`docs/早上看这里.md`](docs/早上看这里.md) —— 按日期记录的开发日志（v1→v18：功能、修复、性能、踩坑），推荐先看它。
- [`app/README.md`](app/README.md) —— 3DBP Studio 桌面版说明。
- `docs/showcase/` —— 演示视频 `showcase_28s.mp4` 与分镜截图。

## 许可证与声明

- 本仓库**代码**以 **MIT License** 发布，见 [`LICENSE`](LICENSE)。
- **注意**：`godot/assets/`、`assets/`、`app/assets/` 中的场馆模型/贴图/角色模型等游戏美术素材来自
  《第五人格》相关资源，**版权归原权利人，不在 MIT 许可内，仅供非商业学习研究**；
  第三方组件与素材来源详见 [`NOTICE.md`](NOTICE.md)。BP 宿主（neo-bpsys-wpf）与 3DViewerIDV 不包含在本仓库中。
- 本项目为面向 **《第五人格》IVL（Identity V League）** 赛事的非官方社区项目，与网易 /《第五人格》官方、IVL 赛事官方及 BP 宿主作者均无隶属或合作关系，相关名称与标识归各自权利人所有。
