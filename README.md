# 动漫小镇 — Godot Mac 版（P2 全量移植）

基于 `GODOT_MAC_GDD.md` 第 13 节冻结范围，用 Godot 4.7.2-stable 重建 Three.js 网页版的 10 个功能域。

本仓库由 [3dtown](https://github.com/wanzaixiaoxin/3dtown) 中的 Godot 工程拆分而来，独立维护；网页版主工程见上方链接。设计文档 `GODOT_MAC_GDD.md`、`GODOT_MAC_ASSESSMENT.md`、`GODOT_GAP_ANALYSIS.md` 位于仓库根目录。

## 运行

```bash
# 编辑器打开工程（GODOT 指向本机 Godot 4.7.2-stable 可执行文件）
GODOT=/Applications/Godot.app/Contents/MacOS/Godot
"$GODOT" --path .

# 导出 Mac 应用
"$GODOT" --headless --path . \
  --export-release "macOS" build/Town.app
```

## 模块契约

| 模块 | 职责 | 引用编号 |
|---|---|---|
| `autoload/config.gd` | 全域常量：城市尺度、19 分区、天际线、配色、时辰、车流、NPC、机位、建造 | GF1–GF10 |
| `autoload/placement.gd` | 唯一占位真源：reserved（道路/水域）与 occupied（建筑/树），消除穿模 | GF1,GF2,GF5,GF6,GF8 |
| `autoload/game_state.gd` | 运行期状态 + 信号总线（time/weather/view/viewpoint/builder/plan） | GF3,GF4,GF7,GF9,GF10 |
| `autoload/perf.gd` | 帧时间采样与渲染统计 | GF10 |
| `main/main.tscn` | 组合 11 个子节点，自适应分辨率 | GF1–GF10 |
| `city/` | 19 分区 + 3 地标 + 4 档天际线，6 组 MultiMesh | GF1 |
| `ground/` | 520m 地面、14 条路、城墙、广场、步行街铺装 | GF1 |
| `pedestrian/` | 350m 步行街、84m 骑楼、50 店铺、灯笼串、牌坊 | GF2 |
| `scenery/` | 水系、亭、假山、绿化、船、瀑布 | GF8 |
| `traffic/` | 128 辆 8 车型、信号灯、车灯、夜间减量 | GF5 |
| `npc/` | 程序化人形/动物，店主/访客/行旅行为 | GF6 |
| `lights/` | 4 时辰×晴雨、雾/曝光/夜灯、星空/雨丝 | GF7 |
| `player/` | 第一人称 WASD+跑跳+碰撞 | GF3 |
| `camera/` | 俯视/第一人称/航拍 + 街/水/城三机位 | GF3,GF4 |
| `builder/` | 4 工具、15 类放置物、ghost、JSON 存档 | GF9 |
| `hud/` | 顶部按钮栏、设置抽屉、性能 HUD | GF10 |

## 操作

| 输入 | 行为 |
|---|---|
| 顶部按钮 | 视角（俯视/第一人称/航拍）、时辰（晨/午/夕/夜）、机位（街/水/城）、晴雨、建造、规划、设置 |
| `W/A/S/D` | 俯视平移 / 第一人称移动 / 航拍移动 |
| `Shift` | 奔跑 / 航拍加速 |
| `Space` | 第一人称跳跃 / 航拍上升 |
| `C` | 航拍下降 |
| `右键拖动` / `滚轮` | 俯视旋转 / 缩放 |
| `P` | 循环像素比（0.5/0.6/0.7/0.85/1.0） |
| 第一人称 `Tab` | 释放/锁定鼠标；释放后可点击小地图地标传送 |
| 建造态左键 | 放置 / 选中 / 删除（依工具） |
| 建造态 `R` / `G` / `Delete` | 旋转 / 换色 / 删除选中 |

## 自检

```bash
GODOT=/Applications/Godot.app/Contents/MacOS/Godot
$GODOT --headless --path . --quit 2>&1 | grep -i error          # 导入零错误
$GODOT --headless --path . --script res://tools/check_freeze.gd  # 冻结编号覆盖率
$GODOT --path . res://tools/benchmark.tscn                        # 360 帧基准
```

验收线：2560×1440、≥60fps、draw call ≤150。
