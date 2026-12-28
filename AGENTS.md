# AI Agent 开发与扩展约定（3D 街区 · 城市治理沉浸主干）

## 必读命令
- 全量无头检查：`check.bat`（即 `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/dev.ps1 check`，依次执行 import、`check_freeze.gd` 覆盖率 100%、`self_test.tscn`、`society_test.tscn`、`audit.tscn`、冒烟）。
- 单独跑四层骨架与扩展契约测试：`godot --headless --path . res://tools/society_test.tscn`（期望 `SOCIETY_TEST_RESULT passed=... failed=0`）。
- 一键打开独立 NPC 观察室：`inspect_npc.bat`；游戏内 `J` 打开「街坊与治理手账」，第一人称靠近具名街坊按 `E` 深聊。

## 硬性工程纪律（踩过坑，勿犯）
1. **每个 `.gd` 文件前 6 行必须含 `# ref: GF...` 或 `# ref: PF...`**，否则 `check_freeze` 直接判失败。
2. **引擎基线 Godot 4.8-stable**。不用全局 `class_name` 跨模块耦合（避免并行 Agent 同时新增类名冲突或类缓存未刷新）；跨模块引用用 `const X = preload(...)` 或 `load(path)`。
3. **GDScript 语法雷区**：
   - 三元表达式返回的数组是非类型化 `Array`，不要赋给 `Array[int]`（用 `var a: Array = ...`）。
   - 不要把 `a != "" and b` 这类布尔表达式赋给非 `bool` 变量；`maxf(a, b)` 只收 2 个参数。
   - `snappedf(v, step)` 第二个参数是步长不是小数位数。
   - **禁止用 `AnimationPlayer.pause()` 做定格**（本引擎构建会清空 `current_animation`）；定格用 `speed_scale = 0.0`。
   - 修改代码的 Python 脚本替换必须 `assert count == 1` 且**绝不在同一批工具调用里并行编辑文件和运行测试**（Bash 会读到旧文件导致解析失败挂起进程）。
4. **持久化隔离**：自检/测试工具必须设 `GameState.persist_enabled = false` 与 `Society.persist_enabled = false`。`Society` 存档与 `GameState` 设置存档是两个独立文件，绝不混用。

## Society 四层骨架目录与并行分工（防合并冲突设计）
- `society/society_hub.gd`（Autoload `Society`）：唯一总装门面与跨层协调器，由集成者修改。
- `society/core/`：`contracts.gd`（Schema 校验器 + 条件求值器）、`effects.gd`（声明式效果解释器）、`event_router.gd`、`extension_loader.gd`。契约修改需谨慎，扩展新 condition kind / effect type 时同步补测试。
- `society/characters/`（第一层·人性与关系，Agent A 目录）
- `society/policies/`（第二层·制度翻译；`handlers/` 目录内每个政策处理器一个独立文件，Agent B 目录）
- `society/narrative/`（第三层·故事织机；`arcs/` 人物弧、`dramas/` 冲突模板各自独立文件，Agent C 目录）
- `society/player_arc/`（第四层·玩家弧光，Agent D 目录）
- `society/scenarios/`（情景数据插件目录：**每个新情景一个独立 `.gd` 文件实现 `scenario_spec()`**，多 Agent 新增文件零共享清单修改）
- `society/bridge/`、`society/ui/`（3D 实景与表现层，与纯逻辑隔离）
- `residence/`（住所系统：`building_registry.gd` 纯数据注册表 + `resident_homes.json` 离线分配表 + `residence_world.gd` 3D 六号楼/门阶/门牌池/单元坐标；住户门牌在 `life.home_door`，柜台工位 `home` 不覆盖；**禁止恢复全街进屋人数硬上限**，门口唤人禁用会钳回主街 ±6.15m 的 `_find_free_spot`）

详细 Schema、接口签名与新增内容步骤见 **`society/AGENTS.md`**。

## 人物传记约定
- 传记正文只存独立 `.md` 文件（`biographies/books/`），无任何代码生成传记或种子模板稿，**不写进 `.gd` 代码、不用代码模板生成传记**。
- 传记由大模型按规则离线写作：`./bio.bat --status` 查进度、`./bio.bat --workers 6` 断点续写、`./bio.bat --verify` 严格验收（主要人物 ≥20 万字、市民 ≥5 万字非空白正文）。规则见 `biographies/rules/writing_rules.md`。
