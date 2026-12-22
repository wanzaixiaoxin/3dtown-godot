# Godot 版与网页版差距诊断（2026-11-29）

> 触发：用户反馈「距离 web 版本差距很远，还都是几何图形，各种穿模，人物、动物、植物、车辆、交通、灯光、建筑全面不足」。
> 本轮为**诊断 + 修复方案**，不改代码。所有数字来自实际文件核对，非估算。

## 1. 结论摘要

用户反馈成立，且比表面更严重：**这不是"细节不足"，是资产层与避让层完全没移植**。

| 维度 | 网页版 | Godot 版 | 差距 |
|---|---|---|---|
| 3D 模型 | 37 个 FBX（12MB），含 8 个人物/6 种动物/20+ 建筑 | **0 个** | 全部几何图形替代 |
| 贴图 | 52 张 JPG（1.6MB），PBR 三通道 | **0 张** | 纯色材质 |
| HDRI | 8 张 HDR（5.7MB） | **0 张** | 纯色天空 |
| 避让/碰撞 | `colliders` 数组 + `scenery.exclusion` 遮罩 | **0 条共享数据** | 直接导致穿模 |
| 自定义 shader | 6 处（风摆/水波/粒子/车灯） | 0 | 静态表现 |

Godot 版 draw call 96、72fps 达标，但**达标的是"几何骨架"，不是"城市"**。P2 的"功能等价"标准在这个反馈下需要上调为"视觉等价"。

## 2. 适用口径

- 依据：`assets/` 实测文件清单、`godot-mac-prototype/` 全量 grep、`ground.gd`/`city.gd`/`npc.gd`/`traffic.gd`/`scenery.gd` 的 y 基准核对。
- 引擎事实：Godot 4.7.2 不支持 FBX 直接导入（用 ufbx 需 4.3+ 且实验性），**必须先转 glTF/GLB**。
- 未核验：GLB 转换后的骨骼动画Compatibility、42MB 资产对 16GB 内存的峰值影响——需原型实测。

## 3. 根因归类

### 3.1 P0：资产层缺失（决定"是不是几何图形"）

证据：

```
web版 assets/: 37 fbx + 52 jpg + 8 hdr ≈ 42MB
Godot版引用:   grep load/preload/.fbx/.glb/.png → 仅 main.tscn 一处，零资产
App 包内:      find .app -name '*.png|jpg|hdr|fbx|glb' → 空
```

后果：人物=盒子拼接、动物=盒子拼接、建筑=盒子、树=圆柱+球、车辆=盒子、水面=纯色圆盘、天空=纯色背景。**这是"表示"，不是"表现"**。

### 3.2 P0：避让层缺失（决定"穿不穿模"）

证据——网页版有两套互斥机制，Godot 版都没有：

| 机制 | 网页版 | Godot 版 |
|---|---|---|
| `colliders` AABB | 每栋建筑/店铺/道具注册占位，玩家/车/NPC 共享 | 无，各模块独立随机撒点 |
| `scenery.exclusion` | 36 条配置声明树/石/花避让区 | 无，`scenery.gd` 用 `site` 硬编码点位 |

代码层穿模源（实测 y 基准冲突）：

| 对象 | y 基准 | 冲突 |
|---|---|---|
| 地面 | -0.02 | — |
| 道路 | 0.03 / 0.031 | 与广场 0.05、铺装 0.07 叠层错乱 |
| 广场圆盘 | 0.05 | 与道路同区域 |
| 步行街铺装 | 0.07 | 与道路重叠 |
| 池塘水面 | 0.16 | 高于道路 0.09m，边缘硬切 |
| NPC 身体 | 0.80×s | 脚部 0.29×s，与铺装 0.07 无对齐 |
| 车底 | size.y×0.5+0.16 | 与路面 0.03 脱节 0.13m |

更关键的是**横向穿模**：建筑按 `gx*78` 网格撒点，树按 `site` 硬编码，车走 `ROAD_LINES`，三者没有共享占位——树干长在路中间、车穿过楼角、NPC 走进池塘都是必然结果。

### 3.3 P1：行为与光照简化（决定"像不像活的"）

- 车流：64 辆仅用相位偏移避碰，无真实信号灯状态同步、无跟车减速、无礼让行人。
- NPC：60 个用 waypoint 线性往返，无 A*、无进店、无店主状态机、无步态。
- 灯光：Bloom/tonemap 用 WorldEnvironment 基础档，无网页版的调色链（饱和1.18/对比1.08/暗角0.22/颗粒0.012）。
- 天气：雨丝 340 根、星 220 点，无 HDRI 环境反射、无窗灯错亮、无体积感。

## 4. 修复路径（按收益排序）

### P0-1 资产迁移（解决"几何图形"）

**前置**：Godot 4.7.2 需 glTF/GLB。用 Blender 无头批量转换：

```bash
# 检查是否有 blender
which blender || echo '需要安装 Blender 或用 assimp'
# 批量 FBX → GLB（Blender 4.x Python）
blender -b --python-expr "
import bpy, os, glob
src='/Users/cangshanmuxue/3dtown/assets/models'
dst='/Users/cangshanmuxue/3dtown/godot-mac-prototype/assets/models'
os.makedirs(dst, exist_ok=True)
for f in glob.glob(src+'/*.fbx'):
    bpy.ops.object.select_all(action='SELECT'); bpy.ops.object.delete()
    bpy.ops.import_scene.fbx(filepath=f)
    bpy.ops.export_scene.gltf(filepath=os.path.join(dst, os.path.basename(f)[:-4]+'.glb'), export_format='GLB')
"
```

移植顺序（视觉收益/成本比）：
1. **8 个人物 + 6 种动物**：直接替换几何体，视觉跃迁最大
2. **20+ 建筑模型**：替换 low/mid 档盒子；CBD 塔楼可保留程序化（网页版本身也是）
3. **PBR 贴图**：6 套颜色/法线/粗糙度 → Godot StandardMaterial3D，配 tiling
4. **HDRI**：4 张 → Godot Sky（panorama），按 4 时辰切换
5. **自定义 shader**：草/叶风摆用 Godot 顶点动画；水面用 normal 滚动

### P0-2 避让层重建（解决"穿模"）

在 Autoload 新增 `Placement` 单例，作为**唯一占位真源**：

```gdscript
# autoload/placement.gd 设计草案
extends Node
# 注册：每个模块生成几何时登记 AABB
func register(kind: String, aabb: AABB, owner: Object) -> void
# 查询：树/车/NPC/建造放置前询问
func is_free(pos: Vector3, radius: float) -> bool
func find_nearest_free(pos: Vector3, radius: float, max_try: int = 8) -> Vector3
```

- 建筑/店铺/道具生成时 `register()`
- 树/车/NPC 用 `find_nearest_free()` 落位，不再硬编码或纯随机
- 统一 y 基准：定义 `Config.GROUND_Y = 0.0`，道路/广场/铺装用 0.01–0.03 薄层且不重叠区域，所有立体物底面对齐 0.0

### P1 行为与光照增强

- 车流：读 `traffic.js` 的信号灯相位逻辑，加跟车减速、礼让行人
- NPC：用 Godot NavigationAgent3D 替代 waypoint，加进店/店主状态机
- 光照：把自定义调色链搬进 Godot Compositor（或至少用 Environment 的 adjustment 参数）

## 5. 关键风险与门槛

| 风险 | 影响 | 闭合方式 |
|---|---|---|
| ~~Blender 未安装~~ **已核实：本机无 Blender、无 assimp** | 无法直接执行 FBX→GLB | 需先装 Blender（`brew install blender` 或官方 dmg），或改用在线/脚本转换；这是 P0-1 的硬前置 |
| GLB 骨骼动画兼容性 | 人物动作可能丢失 | 转 1 个人物原型验证 AnimationPlayer |
| 42MB 资产 + 16GB 内存 | 是否触发交换 | 原型阶段测峰值 |
| MultiMesh vs 独立模型 | 换独立模型后 DC 从 96 暴涨 | 同类模型用 MultiMesh 实例化，按 mesh 分组 |
| 60fps | 加资产后可能掉帧 | 每批迁移后重跑 benchmark |

## 6. 待确认清单

| 编号 | 问题 | 影响 | 不闭合后果 |
|---|---|---|---|
| Q-A1 | 是否接受引入 42MB 资产（改变"离线零依赖"口径） | 决定 P0-1 是否启动 | 只能继续做几何体，视觉差距无法消除 |
| Q-A2 | **已核实本机无 Blender/assimp**；是否允许安装 Blender（约 300MB） | 决定 FBX→GLB 路线 | P0-1 无法启动，只能停留几何体方案 |
| Q-A3 | 是否要求逐模型视觉对齐，还是"明显更像"即可 | 决定迁移深度 | 可能过度投入在某个模型上 |
| Q-A4 | 穿模是先修（保 72fps 骨架）还是随资产一起修 | 决定排期 | 先修可快速改善观感 |
| Q-A5 | 是否保留程序化 CBD 塔楼 | 影响 20+ 建筑迁移范围 | 网页版 CBD 本身就是程序化，保留合理 |

**我的建议**：先做 Q-A4（P0-2 避让层，半天，立刻消除穿模）验证方向，同时确认 Q-A1/Q-A2 后启动 P0-1 资产迁移。不要继续在原几何体上堆细节——那是投入产出比最低的路径。

---

## 7. P0-2 执行结果（2026-11-29 已完成）

用户「开始」授权后执行避让层重建。**本节只解决穿模，不解决"几何图形"——视觉差距仍在，需 P0-1 资产迁移。**

### 7.1 落地内容

| 改动 | 文件 | 说明 |
|---|---|---|
| 新增唯一占位真源 | `autoload/placement.gd` | 空间哈希网格（16m cell）；`register/is_free/find_nearest_free/unregister/box_at/count`；reserved（道路/广场/水域/廊道）与 occupied（建筑/店铺/树/亭）两类 |
| 注册 Autoload | `project.godot` | Placement 在 Config 之后、GameState 之前 |
| 初始化顺序 | `main/main.tscn` | Ground 移到 City 之前，保证道路先注册 reserved |
| 统一 y 基准 | `config.gd` | 新增 GROUND_Y=0.0 / ROAD_SURFACE_Y=0.02 / PAVING_SURFACE_Y=0.03 / WATER_SURFACE_Y=0.035 |
| 地面注册 | `ground.gd` | 14 条路 + 广场 + 步行街廊道 + 4 段城墙注册占位；路面高度 0.03→0.02，广场 0.08→0.04 |
| 建筑避让 | `city.gd` | 分区中心/地标生成前查 is_free，压路则跳过立体建筑只留规划框 |
| 店铺避让 | `pedestrian.gd` | 店铺主体生成前查 is_free |
| 树木避让 | `scenery.gd` | `_try_tree` 手写避让改为 `find_nearest_free`；水域/亭子先注册；荷叶/水面 y 对齐 |
| NPC 避障 | `npc.gd` | 行人每帧查前方 AABB，碰撞沿 X/Z 轴绕行或回退；动物碰撞换目标 |
| 基准诊断 | `benchmark.gd` | 输出 `placement` 统计（occupied/reserved 数量） |

### 7.2 实测数据

| 指标 | 改造前 | 改造后 | 结论 |
|---|---|---|---|
| draw calls | 96 | 94 | 无增长 |
| 三角面 | 150,360 | 151,992 | +1.1%，可忽略 |
| FPS | 72.0 | 72.0 | 无损耗 |
| 占位数量 | 0 | 872 reserved + 1321 occupied | 避让层生效 |

自检：引擎导入零错误、运行 240 帧零错误、冻结编号 18/18=100%、`build/Town.app` 重新导出并启动 180 帧零错误。

### 7.3 仍未解决（P0-1 范围）

| 用户反馈 | 当前状态 |
|---|---|
| 人物/动物是几何体 | **未解决**——需迁移 8 人物 + 6 动物 FBX |
| 建筑是几何体 | **未解决**——需迁移 20+ 建筑 FBX + PBR 贴图 |
| 植物是几何体 | **未解决**——需 PBR 贴图 + 风摆 shader |
| 车辆/交通细节不足 | **未解决**——车造型仍为盒体；行为已简化 |
| 灯光不足 | **未解决**——无 HDRI、无窗灯错亮、无调色链 |
| 穿模 | **已解决**——统一占位真源 + y 基准 |

**硬前置**：本机无 Blender、无 assimp。P0-1 启动前须确认 Q-A1（接受 42MB 资产）与 Q-A2（允许安装 Blender）。

---

## 8. 第一人称不可用排障（2026-11-29 已修复）

**症状**：用户反馈「第一人称视角都用不了」。归类为**功能 bug**，非视觉问题。

### 8.1 根因（引擎探针实测，非推测）

| # | 根因 | 证据 |
|---|---|---|
| 1 | **全场景零碰撞体**——地面/建筑/城墙都是纯 MeshInstance3D，玩家 `move_and_slide()` 检测不到地面 | 探针：切第一人称后 120 帧，玩家 y 从 1.0 掉到 -5.8，`is_on_floor()` 恒为 false；grep 全工程仅 player 自己有 CollisionShape3D |
| 2 | **WASD 前后反向**——相机朝 -Z，但 `forward=(sin yaw, cos yaw)` 指向 +Z | 探针：按 W 玩家往 +Z 走（相机背后） |
| 3 | 按钮夺焦后无法转视角——鼠标捕获条件过严 | 代码审查：`_unhandled_input` 仅在 mouse_mode==CAPTURED 时处理旋转 |

### 8.2 修复

| 改动 | 文件 | 说明 |
|---|---|---|
| 地板碰撞 | `ground.tscn` / `ground.gd` | 新增 StaticBody3D + BoxShape3D（520m 覆盖，顶面 GROUND_Y=0） |
| 建筑碰撞 | `collision.tscn` / `collision.gd`（新增） | 从 Placement 的 occupied 按 tag 前缀（district/landmark/wall/shop/pavilion）批量生成 58 个 StaticBody3D；树不生成避免物理体过多 |
| 移动方向 | `player.gd` | `forward=(-sin yaw, 0, -cos yaw)`，W 朝相机前方 |
| 鼠标重捕获 | `player.gd` | 第一人称下点击画面重新捕获鼠标 |
| 机位冲突 | `game_state.gd` | apply_viewpoint 先退出第一人称，避免双相机争 current |
| 占位接口 | `placement.gd` | 新增 `all_occupied()` 供碰撞层批量读取 |

### 8.3 验收

| 项 | 修复前 | 修复后 |
|---|---|---|
| 玩家 y（120 帧） | -5.8（持续下坠） | 0.83（站稳地面） |
| is_on_floor | false | true |
| W 键位移 | +0.48m（反向） | -0.48m（朝相机前方） |
| 碰撞体数量 | 0 | 58 |
| FPS / DC | 72 / 94 | 72 / 94（无退化） |

引擎导入零错误、运行 240 帧零错误、冻结 19/19=100%、`Town.app` 重导出并启动 180 帧零错误。

**未做**：真实 GUI 内的鼠标捕获/旋转目视验收——headless 下 mouse_mode 恒为 0，需用户在窗口内确认。

---

## 9. P0-3 资产层迁移（一次性收口）

用户指令：`你不要一步步的，你一次性全部搞定，我同意安装所需要的软件`。本轮把 web 版真实资产迁入 Godot 工程，并完成视觉回归。

### 9.1 资产转换与导入

| 项 | 结果 |
|---|---|
| Blender | 5.3.0（阿里云镜像 dmg，本地 `/tmp/godot-install/blender-app/Blender.app`） |
| FBX → GLB | 37/37 成功，`CONVERT_DONE ok=37 fail=0` |
| PBR 贴图 | 22 张主贴图（6 套 color/normal/roughness）导入 Godot |
| HDRI | 4 张（morning/noon/afternoon/night），实测 1024×512 equirectangular |
| GLB 结构探针 | 37/37 均含 MeshInstance3D，旧探针 `meshes=0` 系 int 按值传递缺陷 |

### 9.2 模型接入范围

| 模块 | 接入内容 | 实例数 |
|---|---|---|
| `city.gd` | qhouse/House/老宅轮换，古镇核心 x=±22/38/54 带 | 42 |
| `pedestrian.gd` | 7 种古镇店面轮换，门面朝街心 | 35 |
| `npc.gd` | 近景 3 套人物模型（前 20 名 NPC）+ 7 种动物 | 20 + 12 |
| `scenery.gd` | 水井/风车/谷仓/鸡舍/寺庙/老宅 | 9 |
| 合计 | `Assets.stats().instances` | 118 |

### 9.3 关键缺陷与修复

| 缺陷 | 根因 | 修复 |
|---|---|---|
| 全场建筑/树木纯白 | Godot 4 的 `StandardMaterial3D.vertex_color_use_as_albedo` 默认 false，MultiMesh instance color 未参与着色 | 所有 MultiMesh 材质统一开启 `vertex_color_use_as_albedo` + `vertex_color_is_srgb` |
| 19 个分区高楼整片消失 | 分区占位框半宽 0.42×78=65m，横跨 x/z=100 道路，全部 `is_free=false` 退化为规划框 | 半宽缩到 0.26×78，并加 `find_nearest_free` 二次取位 |
| 地标变成纯橙黄巨柱 | landmark 材质 `emission_energy_multiplier=0.9` 作用于全部体块 | 降到 0.12，仅保留轮廓辉光 |
| GLB 模型底部对齐错误 | AABB.position 是最小角点，偏移应为 `center_y - h/2` 而非 `center_y` | 修正 `Assets.instance_model()` |
| 探针 `meshes=0` | 递归计数函数 int 按值传递 | 改为返回累计值，新增 `tools/probe_models.gd` |

### 9.4 验收数据

| 指标 | P2 几何版 | 本轮资产版 |
|---|---|---|
| draw calls | 96 | 302 |
| 三角面 | 150,360 | 434,322 |
| 帧时间（无 vsync） | 13.89ms | 8.33ms |
| FPS（无 vsync） | 72 | 120 |
| 真实模型实例 | 0 | 118 |
| HDRI 缓存 | 0 | 1 |
| PBR 贴图缓存 | 0 | 15 |
| 冻结编号覆盖 | 100% | 100%（22/22） |

引擎导入零错误、主场景 180 帧零错误、导出包 120 帧零错误。昼夜三机位已用引擎内截图（`tools/capture.gd`）目视验收：白天可见真实瓦顶老宅、木纹骑楼、彩色行道树与霓虹玻璃高楼；夜间灯笼发光、路面纹理可辨、地标不再过曝。

### 9.5 未闭合

| 项 | 状态 | 闭合方式 |
|---|---|---|
| Q3 Apple Developer ID / 公证 | 未闭合 | ad-hoc 签名仅本机可运行，外发需 Developer ID 重签名+公证 |
| 第一人称真实窗口目视 | 未做 | 需用户双击 `Town.app` 在窗口内确认鼠标捕获与旋转 |
| 37 个 GLB 中剩余 10 个 | 未接入 | 已转换待用，当前 27 个被实际加载 |

---

## 10. 布局 / 地面 / 树木 / 建筑材质纠偏

用户反馈：`房屋建设布局，地面材质，树木质感，建筑材质都不对`。本轮以 web 版为唯一验收基准逐项对齐，不做主观发挥。

### 10.1 根因与修复

| 反馈项 | 根因（已核验） | 修复 |
|---|---|---|
| 房屋布局 | web 版 `CITY_ZONES` 是原始格坐标 `×3.125` 的内环 4×4 功能分区 + 外环带状设施；Godot 用 `gx×78`，中心错位 28–72m，且完全缺 `BLOCK_CENTERS` 街坊填充 | `config.gd` 换成 19 个 web 版坐标分区；`city.gd` 加 6×6 街坊填充（本轮生成 13 块）、`parking` 专用建造、小街区按 18m 缩放体块 |
| 地面材质 | web 版 `grassTexture(60)`、`roadStone=stone_paving repeat18`、`cobble repeat4`、`wallStone=brick repeat14`；Godot 是 granite repeat32 + stone repeat8 的灰色地 | `stone_paving` 三通道直接复用 web 原文件（SHA-256 一致）；新增 `tools/generate_web_textures.py`，按 web Canvas 算法导出 `ground_grass.png`，保持 repeat60 |
| 树木质感 | web 版是 `树皮树干 + 3 分枝 + 5 簇 alpha 叶片交叉卡片 + 风摆`；Godot 是彩色球柱树 | 按 web 算法导出 `leaf_green/dark/autumn`、`blossom`、`willow`；树干改用 web `woodTexture(66,40,26)` 输出的 `trunk_wood.png`；4 组叶色 MultiMesh（428 树 / 2140 叶片簇 / 6 DC），显式写 `instance_color=WHITE` |
| 建筑材质 | `city.gd` 把 `roof` 的 normal/rough 与 `plaster_color` 的 albedo 混搭；GLB 白模无 albedo 贴图，整片纯白 | 按 web 版 `materials.js` 重设 plaster/granite repeat2；GLB 按用途补 `beige_wall` / `wood_plank` 贴图并压暗去糖果感；门店从亮橙杉木改深棕主木纹 |

附带修复：人物/动物 GLB 自带 44/6 条骨骼动画（Idle/Walk/Run），接入按移动状态切换；此前用 `is_playing` 做重播条件会把骨骼钉在第 0 帧（T-pose），已改为仅目标动画变化时 `play()`。

### 10.2 验收

引擎导入零错误、主场景 120 帧零错误、冻结 22/22=100%、导出包 120 帧零错误。昼夜三机位引擎内截图目视：草地/石板路分区清晰、功能街坊成网格、树冠可辨为绿色团块、老宅蓝灰瓦顶与米色墙面分离、店面不再刺眼橙色。

基准（2560×1440，`--no-vsync`，360 帧）：`DC=298`、`frame_ms=16.74`、`fps=60.0`、`primitives=494392`、`occupied=1637`、`reserved=872`。16.74ms 达到 60fps 的 16.67ms 预算边界。导出 `build/Town.app` 234MB Universal（x86_64+arm64），导出包 120 帧启动零错误。

### 10.3 网页版树木/地面素材精确复用（2026-12-03）

- 地面 `stone_paving` 的 color/normal/roughness 与 web 源文件 SHA-256 完全一致；草地由 `tools/generate_web_textures.py` 复刻 `materials.js::grassTexture(60)` 的 512px Canvas 算法。
- 叶片、暗叶、秋叶、樱花、柳条、草地卡片、花朵卡片与树干木纹均按 `scenery.js` / `materials.js` 的尺寸、颜色、数量与形状算法导出；随机数使用固定种子，保证可复现。
- 树冠使用 web 版 2.9×2.4 比例与 5 簇布局。三向 60° 卡片实测降至 57–58fps，因此 Mac 版优化为两向正交卡片；贴图来源与树冠比例不变，最终 60.0fps。
- 叶片卡片关闭投影以控制透明过绘，树干/分枝、建筑、地面阴影保留。Godot 4.7 的双面材质使用 `cull_mode = CULL_DISABLED`，旧的 `double_sided` 会触发兼容警告。

### 10.4 未闭合

人物近景骨骼动画的最终观感仍需窗口内目视；Q3 Developer ID 签名公证未闭合；37 个 GLB 中剩余 10 个未接入。

## 11. 八项缺陷一次性收口（2026-12-05）

> 触发：用户反馈「树干和树叶没连在一起、树干像有三条腿、道路全黑、建筑穿模、空中悬浮方块、人物没用 web 版人物、NPC 大小不对、NPC 卡着不动」。

### 11.1 根因与修复

| 反馈项 | 根因（已核验） | 修复 |
|---|---|---|
| 树干与树冠脱开 | 叶片卡片网格以**底边**为原点，簇偏移 0.9s 全部加在树干顶之上，中间留出空隙 | `_crossed_card_mesh` 改为以簇中心为原点（y 从 `-h/2` 到 `+h/2`） |
| 分枝像三条腿 | 分枝圆柱中心放在 `(cos a, sin a)` 偏移处，但 `Basis(UP,a)*Basis(FORWARD,0.72)` 把 Y 轴倒向 `-sin a`，方向与偏移相反，分枝横穿树干 | 改为 `attach + axis * (branch_len * 0.5)`，`axis = basis.y.normalized()` |
| 道路全黑 | ① `_merge_boxes` 的 ArrayMesh 缺 `ARRAY_TANGENT`，而材质开了法线贴图；② 夜间环境光直接用近黑天空色 | 补每顶点切线；环境光改 `sky.lerp(Color(0.62,0.68,0.82), 0.55)`，夜间 ambient 0.85 |
| 建筑穿模 | 古镇民居/园林道具/店铺模型用估算方框 + 随机斜放，框小于模型实际占地 | 全部改 `Assets.measure()` 实测包围盒 + 仅 0/90/180/270° 朝向 + 包围盒中心对齐格点；街道立面与骑楼分段生成 |
| 空中悬浮方块 | 车站 y=13~15 雨棚无支撑；`_generate_street_fronts` 在 y=5.7 加了一条无支撑横梁 | 雨棚补 6 根立柱落地；删除该横梁，立柱/檐梁限制在骑楼段之外 |
| 人物不是 web 版人物 | `instance_model(..., "plaster")` 无条件覆盖角色 albedo/normal；且 FBX→GLB 后材质 `transparency=ALPHA_SCISSOR` + `albedo alpha=0` 把整张网格裁掉 | 人物/动物传 `pbr_set=""`；新增 `sanitize_materials()` 强制不透明 + alpha=1 |
| NPC 尺寸不对 | `_sync_real_human/_critter` 每帧用未缩放 basis 覆盖 transform，丢弃 `instance_model` 设好的缩放（实测人物高 4.84m） | 在 `_human_nodes`/`_critter_nodes` 存 `scale` 并在同步时 `.scaled(...)`；复测人物 1.62m、动物 1.50m |
| NPC 卡着不动 | ① 避让用 `Placement.is_free()`，把 `reserved`（道路/步行街廊道）也当阻挡；② 店主站位 `SHOP_X_OFFSET=10.1` 落在店铺占位框体内；③ 被建筑挡住时原地顶墙 | 新增 `is_free_actor()` 只避让 `occupied`；新增 `DOOR_X=5.6`；被挡时跳过当前路点 |
| 人物 T-pose（两轮） | ① 片段 `loop_mode` 全为 NONE，播完回 rest；② GLB 内 `Armature\|*` 那套片段手臂旋转轨道只有 1 个关键帧且等于绑定姿势（退化片段），被按列表顺序优先选中 | 强制 `LOOP_LINEAR`；新增 `_clip_is_real()`（≥3 条旋转轨道含 ≥2 关键帧）+ `_armature_name()` 前缀优先 + 性别过滤 |
| 车辆开进步行街 | 车流路网包含 0.0 线（x=0 是步行街廊道、z=0 穿中心广场） | 路网排除 `abs(line) <= 0.01` |

### 11.2 本轮追加的视觉缺陷（截图复核发现）

| 缺陷 | 根因 | 修复 |
|---|---|---|
| 路面/铺装纹理被拉成条纹 | `_merge_boxes` 完全没有 `ARRAY_TEX_UV`；`PlaneMesh`/`CylinderMesh` 自带的 0..1 UV 在 14m×180m 的步行街铺装上长宽比悬殊 | 全部地面网格改用**世界空间 UV（米 / tile）**：`GRASS_TILE=5`、`ROAD_TILE=5`、`PLAZA_TILE=4`、`WALL_TILE=3`、`PAVING_TILE=3` |
| 草地整片消失 | 自建 quad 的三角形绕序 `(v1-v0)×(v2-v0)` 指向 `-Y`，被背面剔除 | 索引改 `[0,1,2,0,2,3]`；base/plaza 材质 `cull_mode = CULL_DISABLED` 兜底 |
| 草地荧光绿 / 墨绿 | 正午 `ambient=1.0 + sun=1.3` 把无 roughness 贴图的草地照到过曝 | 正午降到 `ambient=0.66 / sun=1.15`，晨间 `0.62 / 1.0`；草地 tint `(0.84,0.90,0.80)` |
| 骑楼屋檐像一整块石板 | 瓦顶与柱/梁共用 `_stone_mat()`（石板贴图），且 `BoxMesh` 每面 0..1 UV 在 3.4m×85m 面上严重各向异性 | 新增 `ArcadeRoofs` MultiMesh + `grey_roof` PBR；`pedestrian`/`city`/`scenery` 的 BoxMesh 材质统一改**世界坐标三平面投影**（`uv1_triplanar` + `uv1_world_triplanar`） |
| 树冠稀疏像散点 | 叶簇只有 5 个、卡片两向正交、`alpha_scissor_threshold=0.38` 裁掉大量半透明叶缘 | 叶簇扩到 9 个（上下两层）、卡片改三向 0/60/120°、尺寸 2.9×2.4 → 3.2×2.7、阈值 0.38 → 0.22、`DIFFUSE_LAMBERT_WRAP` 让背光叶面有亮度 |
| 鸟/狐完全静止 | `animal_bird` / `animal_fox` 的片段只有 1~2 条骨骼轨道有多个关键帧，过不了「真动画」判定 | `_play_cached_anim` 在 `valid` 为空时退回全部可用片段；复测 12/12 动物都在播动画 |

### 11.3 验收数据（2026-12-05）

- 引擎导入零错误；主场景与导出包运行零 ERROR/SCRIPT/Parse。
- 冻结编号 **23/23 = 100%**。
- 基准（2560×1440，360 帧）：`DC=304`、`frame_ms=13.89`、`fps=72.0`（vsync 上限）、`primitives=477322`、`occupied=1666`、`reserved=872`。
- 几何审计：20/20 人物 90 帧内位移（max_delta 1.58m）；人物 AABB 高 1.62m、动物 1.50m；`TreeTrunks` top 3.44 与 `Leaf*` bottom 1.33~1.38 重叠；悬空构件仅 `Windmill_Blades` 与 `Barn_Window`（正常附属）。
- 生成量：`infill_blocks=13`、`real_ancient_houses=43`、`real_shops=45`、`real_props=9`、`card_trees=428`、`leaf_instances=[1449,756,756,891]`、`real_humans=20`、`real_animals=12`、`Landmarks=10/10`。
- 导出 `build/Town.app` 263MB Universal（x86_64 + arm64），导出包 180 帧启动零错误。
- 近景截图目视（`proof/close_people.png` / `close_tree.png` / `close_road.png`）：人物行走姿态自然无 T-pose、石板砖缝清晰、骑楼瓦顶有瓦片纹理、草地自然草绿、树冠饱满且与树干相连。

### 11.4 未闭合

- Q3 Developer ID 签名与公证未闭合（当前为 Godot 模板自带签名）。
- 第一人称 GUI 鼠标捕获仍需实机目视。
- 人物贴图为 GLB 自带低分辨率贴图，近景偏糊（受源资产限制）。

## 12. 交通系统 / 车辆造型 / 柏油标线 / 建筑立面（2026-12-06）

### 12.1 需求

1. 车辆行驶形态与车辆方向不对；
2. 车辆形态过于抽象，希望更逼真、更多颜色种类；
3. 缺乏交通系统、红绿灯；
4. 除步行街外都是柏油路并有车辆标识线，车辆按标识线行驶；
5. 建筑都是单色调的盒子。

### 12.2 根因与修复

| 缺陷 | 根因 | 修复 |
|---|---|---|
| **车体 / 楼体渲染成「空心盒」** | `Geo.quad/tri` 的绕序约定写反（误以为 Godot 正面为逆时针）。用 `tools/dbg_geo.tscn` 把相机放进立方体内部仍能看到四壁，实测确认面朝内 | `quad/tri` 条件改为 `cross.dot(n) <= 0.0` 保持原序；`ground.gd` 的 `_merge_boxes` 索引改 `[0,2,1,0,3,2]` |
| **车身附件全部错位**（货箱比驾驶室宽、车轮外翻、车灯错位） | `Basis(rot).scaled(size)` 是**全局轴**缩放（矩阵行乘），旋转后尺寸被加到世界轴上。实测 `cargo_basis_z` 变成 `(-2.5,0,0)` | `_write` 改为 `Basis(UP,yaw) * Basis.from_scale(scale)`（先缩放再旋转）。同类 bug 在 `scenery`（亭顶/长椅/栏杆/假山/树枝）、`pedestrian`（灯笼串）、`builder`、`lights`、`npc._write` 一并修正 |
| **树枝像三条腿** | 同上，`basis.scaled(Vector3(s, branch_len, s))` 全局缩放把分枝长度加到世界 Y 轴 | 改 `basis * Basis.from_scale(...)` |
| **车辆靠左行驶** | 右行制坐标推导反了：`right = cross(forward, up)`，沿 +z 行驶右侧是 **-x**、沿 +x 行驶右侧是 **+z** | `_pose()` 两处符号翻转；`ground.gd` 的 `right_sign` 由 `1.0 if vertical else -1.0` 改为 `-1.0 if vertical else 1.0` |
| **车辆互相穿模** | `_spawn_p(idx)` 用 `idx % 16` 取槽，而路网由 `(idx>>1)%4` 决定，导致 idx 与 idx+32 的车落在**同一位置**；跟车只比对同车道编号，漏掉转弯车 | `_spawn_p(slot, slots)` 按「同路同向」分组编号；跟车改为**空间走廊避让**（前方 34m 内、横向重叠即算前车，含转弯车） |
| **车辆形态抽象** | `BoxMesh` 车身 + 盒子车窗 + 盒子车轮 | 放样车体（8 截面）+ 座舱**车漆窗框 + A/B/C 柱 + 内嵌分段玻璃** + 车顶同色 + 圆柱车轮/轮毂 + 轮拱半圆 + 侧裙 + 进气格栅 + 底盘护板 + 前后灯/刹车灯 + 保险杠 + 货车货箱（独立颜色）+ 出租车顶灯/警车警灯；14 种车漆 + 金属漆清漆层 |
| **公交车从侧面能看到 4 个轮子** | 车底镂空，透过车底看到对侧车轮 | 侧裙从车身底边向下延伸到 y=0.15，车轮之间封死；加朝下的底盘护板 |
| **建筑是单色盒子** | 4 个 Tier MultiMesh 的 `BoxMesh` + plaster/granite 材质 | 合并为多 surface ArrayMesh（13 个 surface、4182 个窗四边形）：4 套墙体 PBR + 程序化窗贴图窗阵列（窗框/玻璃/竖横梃/emission mask，亮灯窗由昼夜驱动）+ 石材基座腰线 + 女儿墙压顶 + 屋顶设备 + 高层收分 |
| **幕墙楼整栋发黑** | 墙色直接复用玻璃色 `COL_GLASS(0.318,0.392,0.475)`；改用 `granite_tile`（深色石材）后更黑 | `_box()` 对 high/landmark/mid 组在亮度 < 0.6 时提亮到浅色幕墙；`granite` 材质改回 `plaster` 0.30 平铺 |
| **基座占比过高** | `bh = min(base_h, h * 0.35)`，9m 裙楼基座占 3.15m，窗带被挤到楼顶 | 改为 `h * 0.16` |
| **信号灯看不见** | 灯头 0.38×1.05、灯球 ⌀0.23，远景只有几个像素 | 灯头 0.52×1.50×0.34、灯球 ⌀0.33、杆高 3.9m；新增 `SIGNAL_HEAD_Y` / `SIGNAL_LAMP_GAP` 常量 |
| **标线压到斑马线上** | 车道线段一直画到路口框边缘 | 新增 `line_gap = STOP_LINE_OFFSET + STOP_LINE_W + 0.4`，车道线在停止线前断开 |

### 12.3 新增能力

- **柏油路面**：256×256 程序化沥青 albedo（骨料亮斑/暗坑）+ 由高度梯度生成的法线贴图，roughness 0.92。
- **完整标线系统**：中心双黄实线（主干）/ 单黄虚线（次干）、白色虚线车道分隔、白色实线边线、白色停止线、斑马线；标线在停止线前断开，不压斑马线。
- **车道几何**：主干道 14m（双向 4 车道，车道中心 ±1.75 / ±5.25），次干道 11m（双向 2 车道，车道中心 ±1.75）；`Config.road_width(line)` / `lane_offsets(line)` / `is_traffic_road(line)`。
- **三相位信号灯**：每轴 6s 绿 + 2s 黄，两轴交替（`Config.signal_state(axis, t) -> 0/1/2`）；每个路口 4 个进口方向各立一盏，灯头朝向迎面来车。
- **贝塞尔转弯**：控制点取两条车道线的交点，车头 yaw 由轨迹切线 `atan2(tangent.x, tangent.z)` 决定。
- **右行制 + 停止线**：车辆按车道标识线行驶，红/黄灯在停止线前停车。

### 12.4 验收数据（2026-12-06）

- 冻结编号 **28/28 = 100%**（新增 `common/geo.gd`、`tools/capture_traffic.*`、`tools/capture_shapes.*`、`tools/diag_traffic.*`、`tools/dbg_geo.*`）。
- 引擎导入零错误；主场景与导出包运行零 ERROR/SCRIPT/Parse。
- 基准（2560×1440，360 帧）：`DC=337`、`frame_ms=13.89`、`fps=72.0`（vsync 上限）、`primitives=593530`、`occupied=1646`、`reserved=872`。
- 交通诊断：64 辆车全部在车道内，`overlapping_pairs=0`；`Body0..5` 24/12/9/7/4/8 辆，`Wheels/Rims` 各 256，`SignalPoles/Heads/Red/Yellow/Green` 各 64。
- 建筑：`blocks surfaces=13`、`window_quads=4182`。
- 六种车型（sedan / hatch / suv / van / bus / truck）特写逐一目视：轮廓完整、A/B/C 柱与分格车窗、车顶同色、轮拱与车轮对齐、货箱与驾驶室等宽、公交车 6 格车窗带。
- 导出 `build/Town.app` 278MB Universal（x86_64 + arm64），导出包 180 帧启动零错误。

### 12.5 未闭合

- 用户第 6 条需求在「6」处截断，待补充。
- Q3 Developer ID 签名与公证未闭合（当前为 Godot 模板自带签名）。
- 第一人称 GUI 鼠标捕获仍需实机目视。
- 人物贴图为 GLB 自带低分辨率贴图，近景偏糊（受源资产限制）。
- 夜间亮灯窗、车灯光晕的实机观感仍需夜景截图复核。

---

## 13. 第 25 轮：步行街商铺装扮 + 人物形态/行为/穿模（2026-12-07）

### 13.1 需求

> 步行街的建筑商铺没有任何装扮、标识、招牌；街上的人形态刻板行为僵化，并且穿模

### 13.2 商铺装扮（`pedestrian/pedestrian.gd`）

| 缺陷 | 根因 | 修复 |
|---|---|---|
| **50 家店只落地 21 家** | 店铺位用 `Placement.is_free`，被 `road_h_0.0`（reserved）与被按高度拉成 21m 宽的古镇民居挤掉 | 店铺位改用 `is_free_actor`（只避让 occupied）+ 沿 z 微调 `[0, ±1.5, ±2.5]`；`city.gd` 限制古镇民居面宽 ≤12m / 进深 ≤9m → **50/50 全部落地** |
| **店铺坐在草地上、街心是柏油** | 铺装半宽只有 `STREET_HALF_WIDTH=7m`，且 `PAVING_SURFACE_Y=0.03` 低于柏油路面盒顶面 0.04 | `STREET_PAVING_HALF=14.4`、`PAVING_SURFACE_Y=0.048`、广场 y 改 `PAVING_SURFACE_Y-0.002` |
| **没有招牌/标识** | 无门头系统 | 每家店：门柱+柱础+雀替+门楣、门帘、**木底板+金边+宋体金字招牌匾额**、业态色斜雨棚+波浪垂边+挑杆+吊杆、两侧红灯笼（夜间自发光）、柜台+台面+货架、**8 业态各自的货物**（酒坛/茶具/布卷/药柜/米袋/青花瓷/线装书/客栈杂物）、竖挂单字幌旗、4 种轮换门口杂物；另加 **6 个外摆摊**（木架+斜布棚+柜台+货物+字号幌+小秤+灯笼） |
| **招牌文字与业态对不上** | 2 列 × 4 行图集在 3D 材质里寻址会取到相邻业态那一行 | 改为**每种业态一张独立贴图**（`shop_sign_%d.png` / `shop_flag_%d.png`），UV 恒为 `(0,0)-(1,1)`；`tools/gen_sign_atlas.tscn` 一次性落盘，运行时 `load()`（`ViewportTexture` 在 3D 材质里上下翻转且无 mipmap） |
| **招牌被雨棚遮挡** | 雨棚 y=3.22 与招牌 y=2.98 重叠 | 招牌上移到 3.02（2.69~3.35），雨棚下移到 2.50，门帘 2.06，灯笼 2.02，雨棚与门楣之间加吊杆 |
| **没有可坐的地方** | — | 新增 6 张街边长椅（`BENCH_X=5.45`、`BENCH_Z=[-87,-61,-14]`），注册 `bench_*` 占位并导出 `benches` 数组供 NPC 使用 |

装扮合并为 **19 个 surface** 的 `ArrayMesh`（solid / gloss / glow + 8 店名 + 8 单字），`verts=163422`。

### 13.3 人物形态 / 行为 / 穿模（`npc/npc.gd` 整体重写）

| 缺陷 | 根因 | 修复 |
|---|---|---|
| **一半是盒子拼的人** | `REAL_HUMAN_LIMIT=20`，其余走 MultiMesh 盒子（躯干+头+4 肢） | **48/48 全部用真实 GLB**（`char_male_casual` / `char_female_casual` / `char_male_longsleeve`），删除全部人物 MultiMesh 节点；`visibility_range_end=150m` 自动裁剪远景 |
| **动画只有 Idle/Walk 两态、播完回 T-pose** | 只按 `moving` 二选一；FBX 转出的片段 `loop_mode=NONE` | 动画映射表 `idle / walk / run / standing / clapping / sitting`；强制 `LOOP_LINEAR`；**只用 `HumanArmature\|*` 真动画**（`Armature\|*` 手臂轨道只有 1 个关键帧，播了还是 T-pose）；`ap.speed_scale` 按实际步速缩放；切换带 0.3s 混合 |
| **行为僵化（waypoint 直线往返）** | 店主只在门口 ±1m 踱步；访客沿 z 轴来回；行旅/流动走「城门 → (0,0) → 城门」直线 | **行为状态机**：店主（`tend` 站柜 / `hail` 吆喝拍手 / `arrange` 沿柜台整理 / `greet` 转身迎客）；访客（`stroll` 漫步 / `to_shop→browse` 逛店驻足 / `to_chat→chat` 结伴交谈 / `to_bench→sit` 歇脚）；行旅与流动池（城门或街口进出 → 逛店 → 离开 → 重新进场） |
| **走直线穿楼** | 路线是两点一线 | 全部走**路网**：城门 → 主干道路肩（`ROAD_EDGE=6.6`，外侧车道占 4.3~6.2m）→ 步行街入口；街内一律走 `\|x\| ≤ LANE_HALF(4.2)` 的安全带（避开骑楼柱 6.9 / 花箱长椅 5.45 / 外摆摊 5.65） |
| **NPC 互相穿模** | 没有任何 NPC-NPC 避让 | `_separate()` 分离力（`SEP_RADIUS=0.64`，锚定/店主/坐者不参与推挤）+ `_advance()` 四向滑移避让 `Placement.is_free_actor` + 卡住 1.2s 自动跳路点 |
| **瞬间 180° 掉头** | 每帧直接赋值 yaw | `lerp_angle(yaw, target_yaw, dt*7)` 平滑转向 |
| **坐姿穿进长椅** | 坐姿骨盆 y=0.461、膝 y=0.475、脚 y=0.019（实测），椅面原高 0.485 | 椅面降到 0.365（`box` 中心 0.33）、靠背降到 0.60、椅腿 0.30；节点放在椅心朝街心 `SIT_FORWARD=0.30`（髋在节点后 0.243m、小腿在节点后 0.014m）；`Man_Sitting` 是「坐下→保持 8s」，播到 0.6s 就 `pause()`，避免每 8s 站起来一次 |
| **街上只有两三个人** | 48 人散在 340m 长的街上 | 引入**热点区**（骑楼样板段 `[-106,-2]`）：开局 85% 落在热点区、65% 概率逛热点区的店、65% 概率往热点区走；流动池从街口（z=±182）进出而不是从城门走 250m |

### 13.4 验收数据（2026-12-07）

- 冻结编号 **31/31 = 100%**；引擎导入零错误；主场景运行零 ERROR/SCRIPT/Parse。
- `NPC real_humans=48/48`、`real_animals=12/12`；`PEDESTRIAN real_shops=50`、`decor surfaces=19 shops=50 verts=163422`。
- 基准（1920×929，pixel_scale 0.7，360 帧）：`DC=209`、`fps=60.0`（vsync 上限）、`frame_ms=16.67`、`primitives=678678`、`occupied=1774`、`reserved=872`。
- 引擎内截图验收：`st_crowd` / `st_crowd2`（街面人群）、`st_people`（两人面对面交谈 + 行人）、`st_keeper`（店主在柜台后吆喝）、`st_browser`（顾客站在柜台前）、`st_sitter` / `st_sitter2`（坐姿：大腿搁椅面、小腿在椅沿外、脚落地）、`st_arcade_night`（夜间灯笼 + 招牌 + 行人）、`st_sign_tele`（招牌文字与业态一致）。

### 13.5 未闭合

- Q3 Developer ID 签名与公证未闭合（当前为 Godot 模板自带签名）。
- 第一人称 GUI 鼠标捕获仍需实机目视。
- 人物贴图为 GLB 自带低分辨率贴图，近景偏糊（受源资产限制）。
- 人物只会「拍手」一种手势，缺少更多样的社交动作（受源资产动画集限制）。

## 14. 池塘：动物不下水 + 步态与速度一致 + 锦鲤/金鱼群（2026-12-07）

### 14.1 用户提出的三个问题

| 问题 | 根因 | 修复 |
|---|---|---|
| **动物在池塘里随意行走** | ① `ANIMAL_HOMES` 里 `(-18,18)`、`(-22,10)` 就在池塘（中心 (-16,16)、半径 8.5）里；② 动物避让只用 `Placement.is_free_actor`，**只避让 occupied，忽略 reserved**，而池塘正是 reserved 占位 | 常驻点全部迁到中心区大块空地；新增 `_critter_free()`：池塘按**圆形**（`POND_R+1.15`）禁入、六角亭按方形禁入，再叠加 occupied 检测；行人的 `_actor_free()` 同样加上这两条 |
| **走路速度和步态不一致** | ① 速度写死 0.45~0.63 m/s，动画恒定 1.0 倍速 → 滑步；② fox/bird 的 `Walk`/`Idle` 片段每条轨道只有 1 个关键帧，**播了也是静止姿态**，等于原地滑行；③ 每帧直接赋值 yaw，瞬间掉头；④ 人工上下 bob 让蹄子离地/陷地 | 用探针实测每种片段的**自然速度**（蹄/爪着地期的后退速度），`ANIMAL_GAIT` 建表；**移动速度由步态反推**，播放速率 = 实际速度 / 自然速度；fox 改用 `ArmatureAction_001`（唯一有真关键帧的行走片段），bird 只有扇翅动作 → 改为**盘旋飞行**；改为沿朝向行走 + 有限转弯速率；删掉人工 bob；收步时速度掉到动画最低速率（0.45 倍）以下直接站定 |
| **池塘里没有鱼** | 没有任何鱼资产 | 新增 `scenery/pond_fish.gd`：程序化鱼体（椭圆截面放样 + 尾鳍/背鳍/胸鳍 + 眼睛）+ 顶点着色器摆尾 + boids 群体游动；**22 条锦鲤 + 18 条金鱼**，各自成群 |

### 14.2 顺带修掉的池塘缺陷

| 缺陷 | 根因 | 修复 |
|---|---|---|
| 鱼只能「放在水面上」 | `WATER_SURFACE_Y=0.035` 贴着地面，没有水体厚度 | 水面抬到 0.42（低于石圈顶 0.58）、池底 0.07，**水面改半透明**（alpha 0.58），鱼在池底与水面之间游 |
| 池子右半边透出石板路 | 池塘东侧压在步行街铺装（0.048）上，池底 0.03 低于铺装 | `POND_BED_Y` 抬到 0.07，高于铺装与柏油路面 |
| 池塘石圈是一圈散乱的放射状黑块 | `Basis(UP, a + π/2)` 把盒子长边转到 `(-sin a, 0, -cos a)`，只有 a=0/π 才与切线平行 | 改为 `Basis(UP, π/2 - a)`，长边严格沿切线 `(-sin a, 0, cos a)`，28 段连成完整圆环 |
| 动物半个身子插进墙里 | 动物占地写死 `0.9×1.3`，而牛身长 2.67m | 按 `Assets.measure()` 实测尺寸 × 实例缩放算占地（牛 2.41m、猪 1.92m、马 2.17m、羊 1.34m、狐 1.23m、犬 0.54m），分离半径同步按体型取 |

### 14.3 鱼群实现要点

- **鱼体**：`Geo` 椭圆截面放样（10 段 × 8 环）+ 尾鳍上下两叶（带缺刻）+ 背鳍 + 胸鳍 + 黑色眼睛；锦鲤与金鱼两套轮廓（金鱼更圆、尾鳍更大）。
- **摆尾**：自定义 spatial shader，`VERTEX.x += sin(TIME*rate - VERTEX.z*k) * amp * w²`，`w` 越靠尾部越大；相位/频率/斑纹种子走 MultiMesh `INSTANCE_CUSTOM`。
- **斑纹**：片元里用顶点色 × 实例色做底色，锦鲤按 `INSTANCE_CUSTOM.z` 种子叠加红斑或白斑，腹部统一提亮。
- **游动**：boids —— 同群聚拢（COHESION）+ 对齐（ALIGN）+ 全体分离（SEP）+ 池壁与乌篷船回避；鱼群中心在池内随机游走；速度限制在 `[0.55, 1.5] × cruise`，并有池内硬约束。
- **成本**：2 个 MultiMesh（锦鲤 / 金鱼）= 2 个 draw call，40 条鱼。

### 14.4 验收数据（2026-12-07）

- 冻结编号 **32/32 = 100%**；引擎导入零错误；主场景与导出包运行零 ERROR/SCRIPT/Parse。
- **步态自检（严格判定，不允许靠 clamp 蒙混）**：`PD gait checked=16 mismatch=0` —— 16 只动物的实际速度 / 片段自然速度 与 `AnimationPlayer.speed_scale` 完全相等，片段也与状态一致（走 → `Walk`/`WalkSlow`/`ArmatureAction_001`，站 → `Idle`/`ArmatureAction`，鸟 → 扇翅 `ArmatureAction`）。
- **避让断言**：`PD assert in_pond=0 in_occupied=0` —— 没有任何陆生动物在池塘范围内，也没有任何动物站在建筑/树木占位里。
- 基准（1920×929，pixel_scale 0.7，360 帧）：`DC=223`、`fps=60.0`、`frame_ms=16.67`、`primitives=679070`、`occupied=1774`、`reserved=872`。
- 导出 `build/Town.app` 338MB Universal（x86_64 + arm64），180 帧启动零错误。
- 引擎内截图验收：`dbg_pond_wide`（池塘全景：完整石圈、锦鲤群、金鱼、荷叶、乌篷船、羊在池边草地上、鸟在盘旋）、`pd_koi` / `pd_top`（近景与俯视看鱼）、`pd_overview`（网页版「水」机位）。

### 14.5 未闭合

- 鱼体是程序化几何体，近景不够细腻（无鳞片贴图、无独立摆动胸鳍）。
- 锦鲤只有 5 种底色 + 程序化斑纹，没有真实品种花纹。
- 动物仍只有「走 / 站 / 小跑」三种状态，缺少吃草、蹭痒等行为（受源资产动画集限制）。

## 15. 招牌文字方向 / 样式多样化 / 第一人称视角（2026-12-05）

### 15.1 用户提出的三个问题

| 问题 | 根因 | 修复 |
|---|---|---|
| **很多字是反着的** | ① `quad()` 的 UV v 方向与 Godot 纹理坐标（v 向下）相反，招牌正面文字上下颠倒；② 背面幌旗的 u 方向没有镜像补偿，从街对面看是左右反转 | `pedestrian/pedestrian.gd` 招牌正面改传 `v_bot → v_top` 的 UV，背面幌旗同时翻转 u；文字实测 NCC 10/10 约 0.99 |
| **招牌样式单一，不够接地气** | 所有店铺共用同一张店招图集，只有业态文字在变 | 新增 6 套店招样式（`shop_sign_0..5.png`），加竖招牌（`shop_vsign.png`）、对联（`shop_couplet.png`）、促销横幅（`shop_promo.png`）；`config.gd` 集中声明样式数、图集 cell 与 gutter；样式按 `(index*5 + side)` 轮换，同排店铺不重样 |
| **第一人称像超广角、地面像上坡** | `Camera3D.fov` 是垂直视角，设成 75° 时 16:9 下水平约 107°，边缘拉伸严重；相机放在眼高全量位置且 pitch 未归零，产生地面抬升错觉 | `player/player.gd` 改 `FP_FOV=58°`、`near=0.08`、`far=2000`，相机位置降到眼高中线并显式清零 pitch；三张机位截图复查地平线水平、砖块透视自然 |

### 15.2 验收数据（2026-12-05）

- 冻结编号 **33/33 = 100%**；引擎导入零错误；Godot 工程自检加载规格后 **0 错误 / 1 建议性警告**（inputMap 未定义逻辑动作）。
- 基准（2560×1440，pixel_scale 0.7，360 帧）：`fps=67.0`、`frame_ms=14.90`、`draw_calls=101`、`primitives=216444`；`PEDESTRIAN real_shops=50`、`NPC 48/48 人 + 16/16 动物`、`POND koi=22 goldfish=18` 全部落地。
- 导出 `build/Town.app` **367MB** Universal（可执行 162MB），180 帧启动零 ERROR/SCRIPT/Parse。
- 引擎内截图验收 17 张：街景全景、`sg_row_w/e`、`sg_style_0..5`（6 种样式齐全）、竖招牌 / 对联 / 促销横幅特写、第一人称街景 / 马路 / 俯地、夜间街景；文字均正向可读，无镜像反转。
- 截图脚本 `tools/capture_signs.gd/.tscn` 落盘，可直接复跑复验。

### 15.3 未闭合

- 招牌图集由 `SubViewport` 程序化生成后落盘为 PNG，字体回退依赖机器上的宋体/黑体。
- 竖招牌 / 对联目前只覆盖部分店铺（`index % 4`、`index % 3`），不是每家都有。
- 第一人称偶发有 NPC 贴近相机时短暂遮挡视野（属正常行走路径，非穿模）。

## 16. 商铺与民居材质质感（2026-12-05）

### 16.1 用户问题与根因

用户反馈"步行街商铺和附近房子材质很没质感、没真实感"。三层根因叠加：

| 根因 | 证据 | 修复 |
|---|---|---|
| **GLB 房屋全是白模，无贴图** | 探针实测 qhouse1-5/shop/medieval_house 全部 `tex=0`、`albedo=(0.9063,0.9063,0.9063)`；House1/House2 连 UV 都没有 | `Assets._enhance_walk` 按用途挂 PBR 三通道：古镇民居 `plaster → brick`（灰砖）、商铺 `wood → wood_plank`，保留原色作暖色 tint |
| **白模有 UV 但没开三平面，贴图被拉平** | 探针 `triplanar=0`；GLB 自带 UV 是展开图集，直接采样把纹理压成纯色 | 对增强材质启用 `uv1_triplanar` + `uv1_world_triplanar`，`uv1_scale=0.42`（米制密度），纹理与模型 UV 无关 |
| **墙面贴图本身近乎纯色** | `beige_wall_001_color.jpg` 仅 7KB，实测为均匀米棕；`plaster_color.jpg` 15KB 近乎纯白 | 民居墙改挂 `brick_color.jpg`（清晰灰砖+灰缝），远景街面房 plaster→brick；暖色 tint 抵销灰砖冷调 |
| **商铺门头只有顶点色** | `pedestrian._solid_material()` 仅 `vertex_color_use_as_albedo`，无 normal/roughness | 挂 `plaster_normal/roughness` 世界三平面（scale 1.6、normal_scale 0.35），只改光照起伏不改顶点色配色，避免木/石/布混贴错位 |

### 16.2 验收数据（2026-12-05）

- 冻结编号 **34/34 = 100%**（新增材质探针 `tools/probe_materials.gd`）；引擎导入零错误；工程自检 **0 错误 / 1 建议性警告**。
- 基准（2560×1440，360 帧）：`fps=68.0`、`frame_ms=14.08`、`draw_calls=211`、`primitives=682642`；贴图/材质缓存未膨胀（textures=30、materials=14、enhanced=115）。
- 导出 `build/Town.app` **379MB** Universal，180 帧启动零错误。
- 引擎内截图 `sg_street` / `sg_row_w/e` / `sg_style_0..5` / `sg_fp_*` 重拍：房屋墙面砖纹清晰、瓦纹可辨、街面房由纯色变砖墙、暖灰调自然；招牌文字方向未受影响。

### 16.3 未闭合

- 三平面投影按米制密度铺设，不区分同一模型的墙/檐/基座区域，个别部位纹理走向可能与结构不完全一致。
- 砖墙为统一贴图 + 顶点色 tint 变化，没有按建筑年代/用途区分砖型（青砖/红砖/夯土）。
- 门头 solid 用中性法线而非分部件贴图，近景微观质感仍弱于真实 PBR 模型。

## 第 17 章：材质回滚——从「灰砖城」回到「粉墙黛瓦」（2026-12-05）

### 问题
第 16 章的「修复」实际改坏了：用户反馈「更怪、质感更差、违和、灰蒙蒙」。

### 根因（对照用户认可的 web 版 `assets.js:paintUntexturedBuildings`）
1. **全刷灰砖**：第 16 章把 `ENHANCE_SETS.plaster→brick`、city 程序化墙 `plaster→brick`、街面房也改 brick。灰砖墙 + 灰瓦 = 整街灰蒙蒙，与「古镇风情现代化都市」定位背道而驰。
2. **抹掉色彩层次**：统一暖色 tint 覆盖了 web 版「按模型名哈希选 8 色明快墙色」的逻辑，整街同色板。
3. **门头蒙灰**：给门头 solid（木/石/布/货物混合部件）整片挂灰泥法线三平面，木柱发灰违和。
4. **黄气球灯笼**：跨街灯笼用橙黄 emission（COL_LANTERN），近 imaging 像一串黄气球。

### 修复
- `assets.gd`：白模墙回滚 `plaster→plaster`（暖米灰泥，plaster_color.jpg 本身有污渍纹理），按模型名哈希从 6 色暖色板取墙色（web 版同口径），法线强度 0.85→0.45；木构件挂木纹 × 浅木色。
- `city.gd`：程序化墙与街面房 `brick→plaster`（0.45 密度），恢复粉墙。
- `pedestrian.gd`：门头 solid 移除灰泥法线贴图，回到干净顶点色。
- 跨街灯笼改中国红（C_LANTERN）+ 竖长比例 + 降低 emission，不再是黄气球。

### 验收
- 视觉：墙面回到暖米白粉墙，木柱恢复暖木色，雨棚紫/橙/绿分区清晰，灰蒙蒙消失。
- 冻结 35/35=100%、自检 0 错误、基准 72fps/DC=211、导出 367MB 180 帧零错误。
- 探针 `tools/probe_houses.gd` 新增：确认 qhouse/shop 是单 surface 白模（albedo 0.9063、朝上法线 0.19），无法按墙/顶分离，故整体刷明快墙色与 web 版一致。

### 经验教训
- **不要为了「有纹理」把所有墙面刷成砖**——真实感的来源首先是「材质与建筑类型匹配」（粉墙配黛瓦、木构配木纹），其次才是纹理细节。
- web 版是效果权威标准，改动前先读 `assets.js` / `materials.js` 的既有口径，不要用通用 PBR 思路覆盖。
- 混合部件的合并网格（门头 solid）不要整片挂法线贴图，会统一蒙灰破坏部件配色。

## 第 18 章：四时辰光照物理修正（2026-12-05）

### 问题
用户反馈：早晚上地面/墙面/屋顶反光过强、颜色过于艳丽，中午却突然灰蒙蒙，不符合真实建筑在不同光照下的物理表现。

### 根因（四时辰各自硬编码，无统一物理模型）
1. **夜比昼亮**：night ambient=0.85 > noon 0.66，月光 0.45 过强，路灯 0.35+1.9=2.25 → 夜间地面发白湿亮。
2. **傍晚色偏**：afternoon sun_color=(1.0,0.68,0.42) 过橙 + night=0.35 提前亮灯 + 紫红 HDRI 天空 → 地面染成紫红。
3. **正午洗白**：noon fog=(0.66,0.72,0.78) 亮灰 + fog_density 全时辰固定 0.012 + 环境光固定 lerp 到冷蓝灰 → 石板/粉墙被洗成灰白、无对比。
4. **早晚反光**：sun 能量偏高（1.0/0.9）+ 暖色过饱和，低角度掠射高光过强。

### 修复（按真实物理重建 TIME_PRESETS）
- **太阳能量随高度角**：正午 1.15 > 晨 0.78 > 夕 0.62 > 夜 0.22（仅月光）。
- **环境光昼高夜低**：正午 0.62 / 晨 0.55 / 夕 0.50 / 夜 0.32；环境光色按 night 混合「白天中性偏暖→夜冷蓝」，不再固定冷灰洗白材质。
- **色温收敛**：晨 (1.0,0.91,0.80)、夕 (1.0,0.80,0.60) 不再过橙；night 从 0.35→0.12，傍晚不提前全街亮灯。
- **雾时辰化**：新增 `fog_density` 字段，正午 0.004（能见度最高）→ 晨 0.008 → 夕 0.010 → 夜 0.006；雨天 ×2.2。
- **路灯收口**：能量 0.20+night×1.15（原 0.35+1.9），光池局部不铺满整街。

### 验收
- 四时辰同机位对比图 `tools/capture_lighting.gd/.tscn` → `proof/lt_{morning,noon,afternoon,night}_*.png`：
  正午雾洗白消失、粉墙黛瓦清晰；傍晚紫红地面恢复暖灰石板；夜间地面不再发白、光池局部；晨光暖而不艳。
- 冻结 36/36=100%、自检 0 错误、基准 72fps/DC=211、导出 378MB 180 帧零错误。
- project-spec.json 新增 proof/*.png 截图无 import 元数据的窄口径 ignore（运行时 save_png 产物，不入库不打包）。

### 经验教训
- 昼夜系统必须统一物理模型：太阳高度角→能量/色温、日照→环境光强度。四个时辰独立硬编码必然出现「夜比昼亮」「中午发白」等反物理跳变。
- 雾密度要随时辰变化：正午能见度最高、雾最淡；固定雾密度 + 亮灰雾色会把正午街景整体洗白。
- 环境光色不要用固定冷灰 lerp：会把所有时辰的材质本色（暖米墙、石板）统一染灰。

## 第 19 章：白模民居顶点色分区——从「灰褐纸盒」到「粉墙黛瓦」

### 用户反馈
用户贴截图指出步行街外侧大量民居仍是「灰褐墙 + 白色窗框线框 + 米黄屋顶」的白模盒子，没有真实古镇建筑感。

### 根因（探针实测）
- qhouse1-5/shop 是**单 surface 灰白模**（albedo 0.9063、无顶点色、有 UV、屋顶顶点约 20%），墙/顶/窗框几何拱在一个 mesh 里。
- 旧实现给白模叠三平面 plaster albedo 贴图：在窗框/墙脚等几何凸面上采样错乱 → 发白成「线框」；屋顶跟着刷成墙色（米黄），墙被 tint 成灰褐。
- web 版 `paintUntexturedBuildings` 权威口径：白模整体明快墙色 + 屋顶按法线刷黛瓦，不叠 albedo 贴图。

### 修复（assets.gd）
- 新增 `_is_white_shell()`：单 surface、无顶点色、albedo≈0.9063 才判为白模，绝不误伤多 surface 建筑/人物/带贴图建筑。
- 新增 `_bake_house_mesh()`：按法线+局部高度烘焙顶点色分区——屋顶(ny>0.62)→黛瓦深灰、墙脚(底部14%)→石基、其余→暖米粉墙。
- 白模材质 `vertex_color_use_as_albedo=true`、不挂 albedo 贴图，仅保留法线+粗糙度三平面做微观质感。
- 关键坑：`vertex_color_is_srgb=false` 时顶点色是线性值，HDR tonemap 会提亮；0.20 线性呈浅灰白，黛瓦需压到 0.045 才呈深灰（纯红 1,0,0 探针验证渲染管线正常）。
- 性能：`_bake_house_mesh` 按 mesh id 缓存 + 材质全局单例复用，41 栋白模可合批，避免每栋一份 mesh/材质撑爆 draw call。
- 顺序修正：`instance_model` 先 `sanitize_materials` 再 `enhance_model`，否则 sanitize 的 fix_ 材质会覆盖顶点色 override。

### 验收
- 顶点色实测：屋顶 1460 顶点(黛瓦)、石基 1045、粉墙 5189，材质 vcol=true/tex=false。
- 截图 `hs_east/hs_row/hs_west/hs_overview`：屋顶深灰黛瓦、墙暖米白、墙脚深灰石基，纸盒感消失；街景 `sg_street` 商铺未受影响。
- 冻结 42/42、自检 0 错误、基准 65fps/DC277（pixel_scale 0.7）、导出 388MB 180 帧零错误。
- 新增探针 probe_house_detail.gd / probe_baked.gd / probe_scene_houses_node.gd / probe_window_verts.gd 与验收脚本 capture_houses.gd/.tscn。

### 遗留
- qhouse 窗框是模型几何凸条，和墙共用顶点色，仍是白色线框；模型无独立窗 mesh，无法简单分区。若要深木窗框需改造模型几何或叠窗洞贴片，本轮未做。

### 经验教训
- 单 surface 白模要分区上色，顶点色按法线+高度烘焙是最稳路径，不要靠三平面 albedo（凸面采样必错乱）。
- 线性顶点色经 HDR tonemap 会显著提亮，深色必须取很低的线性值，不能照搬 sRGB 直觉。
- 批量实例化的材质/网格必须缓存复用，否则 draw call 随实例数线性膨胀。

## 第 20 章：五种天空形态——程序化 sky shader 与雾覆盖坑

### 用户需求
晴天蓝天白云、早上朝霞、傍晚晚霞、夜晚星空、雨天乌云密布。

### 根因（探针实测）
- 旧 HDRI panorama 采样出的实际是纯色渐变（无云/无霞/无星），参数给得再对也画不出云层。
- 改为程序化 sky shader 后**画面仍不变**。用纯红 shader 探针定位：替换 shader 后建筑反射变红、天空仍是雾色 → 关键根因是 **Godot 4.7 的 `Environment.fog_sky_affect` 默认为 1**，深度雾把天空整片染成 `fog_light_color`（正午天空像素恰好等于 fog 0.56/0.64/0.72×255）。
- 星空白方块来自两处：① sky shader 星点用 `floor(suv)` 整格加亮，改成格内 `smoothstep(0.20,0.01,length(fract(suv)-0.5))` 径向衰减成细圆点；② Stars MultiMesh 球半径 0.55/4 分段在 200m 外渲染成白方块，缩到 0.09/8 分段并把 emission 降到 0.55。

### 修复（lights.gd + config.gd）
- `_setup_environment()` 设 `_env.fog_sky_affect = 0.0`，雾只作用于地表几何，天空完全交给 sky shader。
- 新增 `_sky_shader_code()`：渐变天色 + fbm 云层（天顶平面投影、带受光/背光面）+ 地平线朝太阳方向的霞光带 + 细星点。
- 新增 `Config.SKY_PRESETS`（morning/noon/afternoon/night/rain 各一套天顶/地平线/云色/霞光/云量/星量），`_apply_time()` 只改 shader uniforms，不再动已调好的光照/雾物理参数；雨天强制覆盖 `rain`。
- 晚霞收敛紫红饱和（用户之前反馈过「早晚颜色过于艳丽」）。
- 新增验收脚本 `tools/capture_sky.gd/.tscn`，同机位拍五形态并打印 shader 参数。

### 验收
- 五张截图 `sky_noon/morning/afternoon/night/rain`：蓝天白云、朝霞、晚霞、星空、乌云密布全部可见，像素值各异（正午天顶 222/230/245、朝霞 231/195/182、晚霞 226/151/130、夜 6/11/27、雨 60/65/74）。
- 冻结 43/43 覆盖 100%、自检无脚本错误、截图 FPS 150–236 / DC 400–495。

### 经验教训
- Godot 4.7 开深度雾后**必须显式把 `fog_sky_affect` 设为 0**，否则任何 sky shader 都会被雾吞掉；这是「参数正确但画面不变」类问题的首选排查点。
- 定位渲染路径问题用纯色 shader 探针最快：看反射变化判断 shader 是否生效，看背景是否变化判断是否被后处理覆盖。
- 星点用格 id 哈希时，必须对 `fract(uv)` 做格内形状衰减，直接整格加亮必成方块。

银橙AI出品，官网 https://yinchengai.cn/，反馈邮箱：yincheng@yinchengai.cn，微信公众号：银橙AI。
