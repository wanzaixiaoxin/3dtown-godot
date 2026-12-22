# Godot 打包 Mac 应用 — 可行性与移植评估

> 评估日期：2026-11-29 · 仅评估，未修改任何代码
> 背景：当前网页版约 15fps，目标 60 稳帧；工作区是纯 Three.js 网页项目，无 Godot 工程、本机未装 Godot。

## 1. 结论先行

| 问题 | 结论 |
|---|---|
| 能不能打包成 Mac 应用？ | **能**。Godot 4 支持 macOS 导出 `.app`，可签名/公证后分发 |
| 是不是"点几下打包"？ | **不是**。当前没有 Godot 工程，需要先移植，本质是**重写渲染层 + 逻辑层** |
| 全量移植工作量 | **约 37–52 人日（7.5–10.5 人周）**，见第 4 节拆解 |
| 性能是否一定提升？ | **不确定**。取决于瓶颈在哪。若瓶颈是 CPU 提交/后处理带宽，Godot 优势明显；若瓶颈是 GPU 填充率，提升有限 |
| 现在该不该做？ | **先诊断，后决定**。未测瓶颈就全量移植，风险是移植完仍不达标 |
| 推荐路径 | 网页诊断 → 若确认 CPU 瓶颈 → 做 5–8 人日验证原型 → 达标再全量移植 |

## 2. 当前项目家底（移植成本的决定因素）

| 指标 | 数值 | 移植含义 |
|---|---|---|
| JS 代码 | **10,475 行 / 17 个模块** | 不是小项目，全量重写以人周计 |
| 资源 | **42MB**（FBX 模型 12M、HDRI 5.7M、贴图 1.6M、免费素材 23M） | FBX/HDRI 在 Godot 有对应管线，转换成本中等 |
| `InstancedMesh` | **29 处** | 对应 Godot `MultiMeshInstance3D`，映射直接 |
| 自定义着色器 | **4 处 `onBeforeCompile` + 2 个 `ShaderMaterial`**（`scenery.js`） | 需改写为 Godot `.gdshader`，是主要难点之一 |
| 骨骼动画 | `FBXLoader` + `AnimationMixer` + `SkeletonUtils.clone`（`assets.js`），NPC 1720 行 | Godot 用 `Skeleton3D` + `AnimationPlayer`，需重做克隆与混合逻辑 |
| 后处理链 | Render→SSAO→Bloom→Output→Grade→FXAA（6 Pass，`postprocessing.js`） | Godot 内置 SSAO/Bloom/FSR，调色与 FXAA 需自定义 `Compositor` |
| 每帧更新入口 | `updateNPCs` / `updateTraffic` / `updateWind` / `updateMist` / `updateRain` / `updateBoats` / `updateWaterfall` / `updateDistrictLOD` | 需重排为 Godot `_process` / `_physics_process` 与线程任务 |

## 3. Godot 4 在 Mac 上的技术现状（已核实）

### 3.1 渲染后端

- Godot 4 的现代渲染器（Forward+ / Mobile）基于 `RenderingDevice` 抽象，底层历史上以 Vulkan 为主；macOS 曾长期依赖 MoltenVK 转译层。
- **Godot 4.8 开发版变更日志出现 `Rendering: Metal: Fix crash on startup`**，说明主干已存在原生 Metal 后端。但原生 Metal 是否已在当前稳定版默认启用、与 Forward+ 的完整度如何，**需下载对应版本实测确认**，不要按"必然更快"假设。
- 兼容渲染器基于 OpenGL 3.3 / ES 3.0，在 Mac 上走 ANGLE over Metal，适合低端设备但功能受限。
- 引擎自带：自动遮挡剔除、自动网格 LOD、FSR 动态分辨率、内置 SSAO/SSIL/VoxelGI/SDFGI——这些正好对应你当前项目里手写或缺失的能力，是移植的主要收益来源。

### 3.2 资源管线

- **FBX**：Godot 4.3+ 默认用 `ufbx` 导入 FBX，内部仍走 glTF 导入路径；4.2 及更早需 `FBX2glTF` 命令行工具。建议直接用 4.3+，避免额外工具链。
- **骨骼动画**：FBX 导入后生成 `Skeleton3D` + `AnimationPlayer`；但 `assets.js` 里 `SkeletonUtils.clone` 那套"安全深克隆骨骼 + 共享 geometry"的逻辑在 Godot 中需要改用打包场景（PackedScene）实例化，属于重写而非翻译。
- **HDRI / 纹理**：`.hdr` 可作为环境天空，`jpg/png` 正常导入；材质需从 `MeshStandardMaterial` 映射到 Godot `StandardMaterial3D`，注意粗糙度/金属度/AO 贴图的通道约定差异。

### 3.3 打包与分发

| 环节 | 要求 |
|---|---|
| 编辑器 | 下载 Godot macOS 版（Universal，含 Apple Silicon / Intel）+ 导出模板 |
| 导出 | 项目设置 → 导出 → 添加 macOS 预设 → 导出 `.app`，可打 DMG/ZIP |
| 签名 | 默认 ad-hoc 签名；**发给别人会被 Gatekeeper 拦截**，需右键"打开"绕过 |
| 公证 | 正式分发需 Apple Developer ID 证书（年费）+ Xcode 命令行工具 + 开启 Hardened Runtime / 禁用 Debug 权限 + 上传公证 + staple 票据 |
| 路径 | 从下载目录运行会触发路径随机化，应用内应避免使用相对路径访问资源 |

## 4. 移植工作量拆解

| 模块 | 行数 | 移植难度 | 预估人日 |
|---|---:|---|---:|
| `config` / `materials` / `textures` / `appearance` | 767 | 低 | 1–1.5 |
| `districts` + `scenery` + `world`（程序化几何） | 3,667 | **高** | 8–12 |
| `npc` + `assets`（骨骼动画与 AI） | 2,147 | **高** | 8–10 |
| `traffic`（车流、信号、灯光） | 610 | 中 | 3–4 |
| `commerce` + `builder`（商业街、建造模式） | 1,350 | 中 | 4–6 |
| `main`（输入、相机、UI 绑定、存档） | 1,031 | 中 | 4–5 |
| `postprocessing` + `glow`（后处理链） | 171 | 中 | 2–3 |
| HTML/CSS 界面 → Godot `Control` 节点 | — | 中 | 3–4 |
| 资源转换 + 视觉对齐调试 | — | 中 | 2–3 |
| macOS 导出 + 签名公证 | — | 低 | 1–2 |
| **合计** | **10,475** | | **约 37–52 人日** |

**验证原型**（只做一块城市场景 + 车流 + 夜景，固定在目标 Mac 上测帧）：**5–8 人日**。这是最划算的一步。

## 5. 性能收益预判

分三种瓶颈情形，这是决定"值不值得移植"的关键：

| 当前瓶颈 | Godot 能否解决 | 预期收益 |
|---|---|---|
| **CPU 提交 / draw call 过多** | 能。引擎级自动批处理、DAG 渲染图（4.3+）、多线程渲染 | 中–高，可能 1.5–3× |
| **后处理带宽 / SSAO** | 能。内置 SSAO 有更细的质量档，FSR 可动态降分辨率 | 中，约 1.3–2× |
| **GPU 填充率**（像素数太多） | **不能直接解决**。任何引擎都要画同样多的像素，只能靠动态分辨率/LOD | 低，约 1.0–1.3× |
| **JS 主线程逻辑更新** | 能。GDScript/C# 无浏览器沙箱，且可上线程 | 中–高 |

**诚实结论**：Godot 的优势是"引擎级的剔除/批处理/LOD/动态分辨率"，而不是"原生窗体天然更快"。如果 15fps 的根因是填充率，移植完可能仍在 20fps 附近。

## 6. 主要风险

| 风险 | 说明 | 缓解 |
|---|---|---|
| **瓶颈未测就移植** | 最大的风险。可能投入 10 人周后帧率仍不达标 | 先跑 `__perf` 诊断，确认瓶颈类型 |
| 自定义 shader 视觉对齐 | 4 处 `onBeforeCompile` + 2 个 ShaderMaterial 需改写为 `.gdshader` | 原型阶段先验证一处水面/建筑 shader |
| 骨骼动画克隆逻辑 | `SkeletonUtils.clone` 那套机制无直接对应 | 改用 PackedScene 实例化，原型阶段验证 |
| Metal 后端成熟度 | 稳定版是否原生 Metal 需实测 | 下载当前稳定版跑一个空场景基准 |
| 分发门槛 | 公证需 Apple Developer ID 年费 | 内部试用可 ad-hoc 签名 + 右键打开 |
| 失去网页分发 | 从"发链接"变成"发安装包" | 保留网页版作为主分支，Godot 版作为独立分支 |

## 7. 决策建议（P0 → P2）

- **P0 — 先诊断（半天）**：在浏览器控制台跑上一轮提供的 `__perf` 流程，记录四组帧时间数字。这一步不做，后面都是赌。
- **P1 — 验证原型（5–8 人日）**：若诊断指向 CPU/后处理瓶颈，做一个最小 Godot Mac 原型：一块程序化街区 + 车流 + 夜景 + 内置 SSAO/FSR，打包成 `.app` 在目标机实测帧率。
- **P2 — 全量移植（37–52 人日）**：仅当原型帧率达到目标（或接近且可优化）才启动。保留网页版，Godot 版独立分支。

**如果诊断指向填充率瓶颈**：不要移植，回到网页版做动态分辨率 + LOD + 视锥剔除，性价比高得多。

## 8. 参考来源

- Godot 文档：macOS 导出 / 在 macOS 上运行 / 可用的 3D 文件格式（FBX 用 ufbx）
- Godot 官方博客：Godot 4.0 渲染架构（Forward+/Mobile/Compatibility）、4.3 DAG 渲染图（后处理场景约 5–15% 帧时间改善）、4.8 dev 6 变更日志（Metal 后端修复）
