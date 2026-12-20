# 第三方组件与素材声明

本项目（3DBP）的**源代码**以 MIT 许可证发布（见 `LICENSE`）。仓库中同时包含或依赖以下第三方内容，
其版权与许可不代表也在 MIT 范围内：

## 1. 运行依赖（不在本仓库内）
| 组件 | 说明 |
|---|---|
| **neo-bpsys-wpf**（BP 宿主, v3.2.7, 作者 PLFJY） | 3DBP 舞台插件（`plugin/`）运行的宿主程序，不随本仓库分发；请从作者渠道获取。 |
| **3DViewerIDV**（BP 的 3D 角色模型插件） | 提供角色模型目录与 `characters_catalog.json`，不随本仓库分发。 |
| **Godot Engine 4.8** | MIT License（© Godot Engine contributors），运行 `godot/` 需要自行安装。 |
| **.NET 10 SDK / Runtime** | MIT License（© .NET Foundation and Contributors）。 |

## 2. 仓库内第三方代码 / 库
| 位置 | 组件 | 许可 |
|---|---|---|
| `character_viewer/vendor/` | three.js（含 addons） | MIT License（© three.js authors，保留原文件头） |

## 3. 美术素材（重要）
- `godot/assets/`、`assets/`、`app/assets/` 中的场馆场景模型（`rfs_arena.glb`、`rfs_stage_shell.glb` 等）、
  贴图、标定得到的机位/灯光数据，以及 `docs/` 中的展示截图/视频，均来自对《第五人格》（Identity V）
  相关场景美术资源的整理与烘焙（含场景几何、贴图、灯光与角色外观）。
- `tools/fetch_characters.py` 仅负责从 **3DViewerIDV 已配置的目录**拉取角色模型资源；角色模型的
  版权归原权利人所有。
- 这些美术素材的版权归原权利人（NetEase / 网易等）所有，**不在 MIT 许可证范围内**。
  本仓库收录它们仅用于**非商业的学习、研究与技术验证**（例如个人直播画面的 3D 舞台展示）。
  请勿将其用于商业用途、公开再分发或其他侵权场景；如版权方提出要求，请删除相应文件。

## 4. 教练 / 观众人物模型
- `godot/assets/coaches/` 中的真人风格人物模型来自 CC0（公共领域）素材，经 Blender 减面与坐姿烘焙后用于
  教练与观众席；具体来源见 `blender/` 目录注释与 `docs/` 记录。

## 5. 免责声明
本项目为面向《第五人格》IVL（Identity V League）赛事的非官方社区项目，与网易 /《第五人格》官方、IVL 赛事官方、neo-bpsys-wpf 作者均无隶属或合作关系；
项目中提到的所有商标、角色名归其各自权利人所有。
