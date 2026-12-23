# 动漫小镇 — PC 城市漫游与互动版

基于 Godot **4.8-stable**（Forward+）打造，目标平台为 **PC（Windows 为主）**。

当前阶段聚焦 **“人在城市里的漫游与互动体验”**：多视角城市漫游、第一人称步行与跳跃、固定机位观景、小地图传送与地标足迹、店铺/长椅/锦鲤/小动物互动、昼夜与晴雨天气、程序化环境音与音效。

> 历史说明：本仓库早期为面向 Mac mini M4 的 Godot 4.7.2 移植工程，`GODOT_MAC_GDD.md`、`GODOT_MAC_ASSESSMENT.md`、`GODOT_GAP_ANALYSIS.md` 保留为历史设计档案（其中提及的建造模式 `builder/` 与未实现的“规划(M)”空壳已在当前 PC 版本中移除）。

## 一键脚本（PC）

根目录提供可直接双击或在终端执行的 `.bat` 脚本，底层统一调用 `scripts/dev.ps1`：

| 脚本 | 作用 |
|---|---|
| `edit.bat` | 用 Godot 编辑器打开工程 |
| `run.bat` | 启动游戏 |
| `check.bat` | 一键全量自检：资源导入 + 冻结标记检查 + 44 项自动化断言 + 场景审计 + 主场景冒烟 |
| `benchmark.bat` | 跑 360 帧性能基准（加 `-TimePreset noon` 测白天阴影场景） |
| `capture.bat` | 渲染三机位昼/夜截图到 `proof/`（不污染用户设置） |
| `export_pc.bat` | 导出 Windows 发布包 `build/pc/Town.exe`（需要导出模板，见下） |
| `dev.bat <action>` | 通用入口，`dev.bat` 不带参数时打印帮助 |

Godot 可执行文件查找顺序：`-GodotPath <路径>` → 环境变量 `GODOT` → `PATH` 中的 `godot` / `godot4` → 常见目录（含本机 `E:\Download\Godot_v4.8\`）。例如：

```bat
set GODOT=E:\Download\Godot_v4.8\Godot_v4.8-stable_win64.exe
check.bat
```

也可以直接调用 PowerShell 脚本（支持更多参数）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/dev.ps1 check
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/dev.ps1 benchmark -TimePreset noon
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/dev.ps1 pack
```

### 打包 PC 版本

- **数据包（无需导出模板）**：`powershell -File scripts/dev.ps1 pack` 会生成 `build/pc/Town.pck`，并自动排除 `tools/`、`proof/`、`build/` 与基准 JSON。
- **完整可执行文件（`Town.exe`）**：需要本机安装 Godot 4.8 导出模板。
  - 方法一：在 Godot 编辑器中 `编辑器 → 管理导出模板 → 下载并安装`。
  - 方法二：执行 `dev.bat export -InstallTemplates`（脚本自动从 Godot 官方 GitHub Release 下载 4.8-stable 模板、安装到 `%APPDATA%\Godot\export_templates\` 并完成导出）。
  - 导出完成后可直接运行 `build/pc\Town.exe`（未做代码签名时 Windows SmartScreen 可能提示，属本地测试正常情况）。

## 操作说明

| 场景 | 按键 / 鼠标 | 行为 |
|---|---|---|
| 通用 | `M` / 顶部“地图(M)” | 显示或隐藏小镇地图；点击地图上的彩色地标徽章：第一人称下传送到该地标，俯视下镜头定位到该地标 |
| 通用 | `H` / “帮助(H)” | 打开/关闭漫游与互动指南 |
| 通用 | `P` | 循环切换像素比（0.5/0.6/0.7/0.85/1.0）；手动切换会自动暂停“自适应分辨率”并弹出提示 |
| 通用 | `Esc` | 优先级：关闭对话 → 关闭帮助 → 退出固定机位（俯视/航拍时）→ 释放鼠标或坐下时站起 |
| 通用 | `Home` | 恢复俯视镜头回城市中心默认构图 |
| 固定机位（街/水/城） | 顶部机位按钮 | 锁定夜景晴天机位观景；按 `Esc` 或点击任意视角按钮恢复自由漫游 |
| 俯视 | `WASD` / 方向键 | 按当前镜头水平朝向平移（旋转镜头后方向依然与屏幕一致） |
| 俯视 | 右键拖动 / 滚轮 | 旋转视角 / 缩放距离 |
| 第一人称 | `WASD` / 方向键 | 行走；`Shift` 奔跑；`Space` 跳跃 |
| 第一人称 | `E` | 互动：与店主聊天小憩 / 长椅坐下或起身 / 撒食喂锦鲤 / 抚摸小动物 / 查看地标导览；对话打开时按 `E` 关闭对话 |
| 第一人称 | `Tab` 或 `Esc` | 释放/锁定鼠标，释放后可点击顶部按钮或右下角小地图；点击画面空白处重新锁定 |
| 第一人称 | 长按/再按方向键（坐下时） | 坐在长椅上时按方向键自动起身 |
| 航拍 | 自动环绕；`WASD` `Space`/`C` `Shift` | 默认自动环绕；按移动键手动接管（方向对齐当前视线），松手 2 秒后恢复自动环绕 |
| 设置面板 | 复选框与滑条 | 显示帧率、自适应分辨率、环境雾、操作提示、环境音与音效开关、音量滑条、像素比档位快捷按钮 |

## 人在城市互动

新增 `interaction/` 模块（挂载于 `main.tscn`，并通过 `GameState` 信号与 HUD 解耦）：

- **喂锦鲤**：第一人称靠近池塘石圈时提示“按 E 撒食喂锦鲤”。触发后水面出现会逐渐减少的鱼食颗粒，锦鲤与金鱼朝撒食点聚拢抢食，伴随水声音效（有 4.5 秒冷却防刷）。
- **长椅歇脚**：靠近街边长椅按 `E` 坐下，视角降至坐姿眼高、朝向街面，仍可转动鼠标看街景；按 `E`、方向键或 `Esc` 起身回到步道。
- **店铺对话**：靠近任意一家店铺柜台按 `E`，与店主对话。8 种业态（酒/茶/布/药/客栈/米/瓷/书）各有问候语、品尝/体验选项和反馈台词，点击选项或按 `E`/`Esc` 推进关闭。
- **抚摸小动物**：靠近地面活动的小动物（牛、羊、狗、狐等）按 `E` 互动，头顶浮出渐隐的爱心气泡并播放轻快音效。
- **地标导览与足迹**：靠近 7 处地标可查看中文导览，支持一键“传送到湖畔喂锦鲤”；靠近地标或其地图传送落点会自动打卡“足迹”（持久化保存，顶部“足迹”按钮可随时查看手账，底部状态栏显示进度）。
- **程序化环境音与音效**（`interaction/ambient_audio.gd` 纯代码合成 `AudioStreamWAV`，无外部音频版权依赖）：白天微风底噪与鸟鸣、雨天雨声、夜晚静风与虫鸣随天气/时辰平滑交叉淡化；第一人称落地移动触发脚步声；另有互动风铃、喂鱼水声、抚摸音。

## 渲染与性能优化摘要

在不削减模型、贴图、灯笼辉光与雨雪表现的前提下完成了以下优化：

- **GLB 表面合并烘焙**（`common/model_baker.gd`）：无贴图纯色面把 `albedo_color` 线性值烘入顶点色；带贴图但不同色染的面按贴图集合分桶烘顶点色、材质统一白底相乘。静态模型跨子网格节点合成一个共享 `ArrayMesh`，骨骼模型按节点合面并完整保留骨骼权重与蒙皮材质。
- **静态资产 MultiMesh 实例化**：44 栋古镇民居（12 组）、50 家店铺主体（7 组）、9 处园林小品（6 组）从上百个独立 GLB 场景节点改为按模型分组的 `MultiMeshInstance3D`。
- **合面与视距裁剪**：步行街 8 组共用同一贴图的幌旗合并为 1 个 surface；路口信号灯小灯珠等微小部件关闭阴影投射；3D 标牌 75m 外裁剪（带描边字体远距离多重绘制开销大）；人物可见距离 95m 并带自淡化；车灯/车牌/后视镜等微小零件关闭阴影投射并设视距裁剪；平地地面关闭自阴影投射。
- **HUD 2D 合批**：小地图底图一次性烘焙为贴图缓存，地标徽章改为“先画全部色块、再画全部文字”的合批绘制与矩形命中；UI 统一使用覆盖中英文的单一系统字体（消除默认拉丁/CJK 双字体来回切换纹理的问题）；顶栏改扁平高亮样式。
- **白天太阳阴影**：白天晴天开启平行光阴影（正交单通道、距离 105m、2 级混合关闭，贴图自阴影地面已排除），夜晚与雨天关闭以省 GPU。
- **车流与状态**：车流 MultiMesh 颜色/custom_data 初始化一次写入、隐藏车辆不重复写矩阵、信号灯状态不变不重写；配置与状态分离，测试工具统一设 `GameState.persist_enabled = false` 隔离用户设置文件。

### 实测性能（Windows PC · GTX 1650 · 画布缩放 0.7）

运行 `benchmark.tscn -- --no-vsync`（360 帧，固定 `pixel_scale=0.7`、自适应关闭、测试不读写用户存档）：

| 场景 | Draw Calls（总渲染通道） | 三角面/帧 | 平均帧耗时 | 验收 |
|---|---:|---:|---:|---|
| 默认夜景俯视 | **138** | 约 88.8 万 | **约 8.9 ms**（约 110 fps） | 满足 `DC ≤ 150` 与 `≥ 60 fps` |
| 白天晴天（含太阳阴影）俯视 | **221** | 约 148 万 | **约 10.3 ms**（约 97 fps） | 满足 `≥ 60 fps` |

## 自检与 CI

`check.bat`（即 `scripts/dev.ps1 check`）按顺序执行：

1. `godot --headless --path . --import`（刷新导入与全局类缓存，保证干净克隆可跑）
2. `tools/check_freeze.gd`（`# ref:` 标记覆盖率 100%）
3. `tools/self_test.tscn`（44 项断言：建造移除验证、引擎与 shader 外置检查、状态信号、固定机位锁定与 `Esc` 退出、机位视线遮挡 AABB 校验、地图传送落点无建筑占用、俯视定位/回城中心、碰撞体生成、长椅坐下/起身、喂鱼聚拢距离收敛、店铺对话选项分支、抚摸动物、地标自动打卡、用户设置文件零改动；失败返回非零退出码）
4. `tools/audit.tscn`（车辆 MultiMesh 就绪实例、模型尺寸、NPC 逻辑位移审计）
5. 主场景 `--headless --quit-after 30` 冒烟

测试与基准、截图工具均通过 `GameState.persist_enabled = false` 隔离 `user://` 存档，跑测试不会改变玩家保存的时辰、天气、音量或足迹。

持续集成配置在 `.github/workflows/ci.yml`：`windows-latest` 自动下载 Godot 4.8-stable，缓存 `.godot/imported`，执行 `dev.ps1 check` 全量无头自检，并用 `dev.ps1 pack` 验证 Windows 导出数据包构建。

## 工程结构

| 目录 / 文件 | 职责 |
|---|---|
| `autoload/config.gd` | 全域常量：尺度、分区、招牌尺寸、时辰/天空预设、车流、NPC、地图地标、固定机位、玩家出生与互动参数 |
| `autoload/game_state.gd` | 运行期状态 + 信号总线 + 设置与足迹持久化（含 `persist_enabled` 隔离开关） |
| `autoload/placement.gd` | 占位真源（`reserved`/`occupied`），含单格快速路径查询 |
| `autoload/assets.gd` | 模型/贴图/材质/HDRI 缓存与实例化出口（统一调 `ModelBaker` 合并） |
| `autoload/perf.gd` | 帧耗时采样与渲染统计 |
| `common/model_baker.gd` | GLB 网格合并烘焙与缓存（静态跨节点合网格、骨骼模型按节点合面） |
| `shaders/` | 外置 `.gdshader`：天空 `town_sky`、鱼鳞摆动 `pond_fish`、车牌图集 `plate_atlas`、游乐场霓虹 `amusement_glow` |
| `interaction/` | 城市互动逻辑 `interaction.gd` 与程序化音频 `ambient_audio.gd` |
| `hud/` | HUD 面板、准星 `crosshair.gd`、小地图 `minimap.gd` |
| `tools/` | 自检、基准、截图工具；一次性探针归档在 `tools/probes/` |
| `scripts/dev.ps1` + 根目录 `.bat` | PC 一键编辑、运行、自检、基准、打包与导出脚本 |
