# Society 四层主干：多 AI Agent 并行扩展契约

本目录实现了「城市治理沉浸体验」的四层可玩骨架。**扩展内容优先走“新增独立数据/规则文件”，不要修改其它层文件或共享清单。**
加载器（`society/core/extension_loader.gd`）会自动扫描本文件规定的插件目录（同时兼容编辑器 `.gd` 与导出 PCK 的 `.gd.remap/.gdc`），并与内置显式清单合并去重——多个 Agent 同时往不同子目录各放一个新文件即可被同时加载，**零合并冲突**。

## 架构铁律：跨层解耦
1. 四层纯逻辑模块均为 `extends RefCounted`（不依赖场景树，可无头秒级测试）。
2. **禁止跨层 `preload` 其它层的业务脚本**（会造成循环引用编译错误）。四层之间通过 `SocietyHub` 门面方法、`Effects.apply_effects` 声明式效果字典、`Contracts.evaluate_condition` 条件字典协作。
3. 所有扩展内容通过 **`society/core/contracts.gd` Schema 校验**。测试会调用 `Society.audit_actor_specs()` 和 `Society.audit_plugins()`；不符合 Schema 的新增内容会导致 `society_test` 失败并在控制台打印具体缺失字段——提交前务必先跑测试。

---

## 目录与插件接口签名（照抄此签名即可自动接入）

### A. 新增一个「情景 + 核心街坊」（第一层角色模板 + 第二/三层场景挂载）
位置：`society/scenarios/<your_scenario>.gd`
```gdscript
# ref: GF10 | 插件：<名称>
extends RefCounted

func scenario_spec() -> Dictionary:
    return {
        "id": "my_unique_id",                 # 全局唯一情景 id
        "title": "情景标题",
        "subtitle": "副标题",
        "summary": "给玩家在治理页展示的背景说明",
        "handler": "my_handler",              # 对应 policies/handlers 的 handler_id()
        "actor_ids": ["my_a", "my_b"],        # 参与表决/议事会的角色 id 列表（关联上面 actor_templates 或已有角色 id）
        "anchor_tag": "my_anchor",            # 3D 桥接锚点标签（扩展新锚点类型在 bridge 中映射）
        "meeting_title": "议题议事会标题",
        "meeting_rounds": 3,                  # 议事会出牌轮数上限（硬约束）
        "vote_rule": {"mode": "civil_code", "part_req": 0.6666667, "yes_req": 0.75},
        # 或 {"mode": "simple_majority", "threshold": 0.5}
        "initial_state": {"stage": "proposal", "progress": 0.0},
        "initial_world": {},                  # 初始 3D 世界构件状态（对应 bridge 已支持的 type，或扩展 bridge）
        "actor_templates": [ ... ],           # 人物模板字典数组，字段见下方 Schema
        "actions": [ ... ],                   # 政策动作数组，字段见下方 Schema
    }
```

**人物模板 Schema（`Contracts.validate_actor_spec` 校验）**
- 必填字符串：`id`（机器键，不要与 name 相同）、`name`、`role_title`、`circle`（社交圈名，同圈成员会受到同伴压力与八卦/食言传播影响）。
- 特质 `traits`（均为 `0.0~1.0` 浮点）：`dignity`（要面子）、`rule_loyalty`（守规矩）、`profit_focus`（重利）、`warmth`（重情）。
- `desire`：`{"text": "他最操心什么", "tag": "sun"}`。
- `secrets`：数组，每项 `{"id": "...", "text": "真实隐情", "hint": "未揭穿前的蛛丝马迹提示"}`。
- 可选：`floor`、`area_share`（面积权重，>0）、`age`、`stress`、`pressure_threshold`、`stance`（-100~100，≥20 记赞成）、`public_concern`、`affinity`、`trust`、`relations`（`{other_id: {"affinity": 30.0, "closeness": 0.5}}`）、`custom_tags`。
- **性格推导与传记正文分离**：
  - 性格推导用 `biography` 结构化字段（`origin, upbringing, belief, fear, habits_text, speech_style, tone_tag`、≥2 条 `turning_points`、≥2 个合法 `imprints`（`scarcity, betrayal, caregiving, discipline, travel, study, craft, shame, community, ambition, loss, forgiveness, authority, quiet_life, greed_lesson`）、`base_traits`）。提供后推导覆盖 `traits` 并生成 7 键 `behavior_params`；不填则 `ActorState` 自动从 `biographies/rules/character_bibles.json` 读取 `BioLibrary.base_bio_for_key`。
  - **传记正文禁止写进 `.gd` 代码、禁止用代码模板拼传记**：正文全部是 `biographies/` 下的独立 `.md` 文件，运行时由 `society/biography/bio_library.gd`（`BioLibrary.get_book(key)`）读取；尚无正式传记章节落盘时只显示中性的离线排队状态卡（`source=pending`），绝不回退代码生成的传记文本。
  - **新增具名角色完整接入传记流程**：在 `biographies/rules/character_bibles.json` 的 `characters` 中补一条该角色的圣经（含 `key="named:<id>"`、`min_chars=200000`、`plan_chars`、`chapter_target`、`pronoun` 与基础字段（origin/upbringing/turning_points/base_traits/base_behavior/imprints/belief/fear/habits_text/speech_style/tone_tag/life_goal 等）），然后运行 `./bio.bat --only <id> --workers 1` 由大模型离线生成大纲与逐章正文；写作规则与提示词在 `biographies/rules/writing_rules.md` 与 `biographies/prompts/`，可直接修改后用 `bio.bat` 执行（`--verify` 严格验收 ≥20 万字）。

**政策动作 Schema（`scenario_spec.actions` 每项）**
- `id`、`label`、`desc`、`handler`（字符串）、`scenario_id`（填本情景 id）。
- `cost`（公共预算消耗）、`political_cost`（政治资本消耗）、`ap_cost`（精力点消耗，0~3）。成本由 `PolicyRegistry` 统一检查与扣除，**处理器内不要重复扣这三项**（若处理器因特殊规则另扣钱，用 `hub.gov.spend` 且自行先判余额）。
- `approach`（沟通风格：`"warm"|"rule"|"interest"|"respect"|"pressure"|"pragmatic"`，驱动玩家的「执政风格一致性/反差说服力」）。
- 可选 `cond`（条件字典，通过 `Contracts.evaluate_condition` 校验）与 `cond_fail_text`。

### B. 新增一个政策/情景规则处理器
位置：`society/policies/handlers/<my_handler>.gd`（一个文件一个类，互不修改）
```gdscript
# ref: GF10
extends RefCounted

func handler_id() -> String:
    return "my_handler"   # 与 scenario.handler 一致

func execute(action_id: String, ctx: Dictionary) -> Dictionary:
    var hub = ctx["hub"]
    # 在这里编排本情景的业务规则：改标志位、调用 hub.apply_stance / apply_trust、设置 3D 构件状态等
    return {"ok": true, "text": "返回给玩家的结果说明（显示在 Toast / 面板里）"}
```
处理器可选实现以下钩子（`SocietyHub` 全部用 `has_method` 检查，不实现也不报错）：
- `custom_talk_actions(actor_id: String, hub) -> Array`：为该角色追加专属深聊按钮，每项 `{"id": "my_act", "label": "...", "desc": "..."}`（返回时 id 不带 `custom:` 前缀，引擎会自动包装）。
- `custom_talk_execute(actor_id: String, action_id: String, hub) -> Dictionary`：处理上面专属按钮（收到的 `action_id` 已去掉 `custom:` 前缀）。成功返回 `ok=true` 时引擎统一扣 1 点精力并打 `talked_<actor_id>` 标记。
- `meeting_cards(scenario_id: String, hub) -> Array`：议事会可打出的策略卡数组。每项 `{id, label, desc, cost, political_cost, approach, effects: [...], log: "发言记录文字", locked: bool, locked_text: "..."}`。每张卡消耗 1 轮发言，受 `meeting_rounds` 上限约束。
- `on_vote_result(scenario_id: String, passed: bool, hub) -> Dictionary`：正式计票结果回调，设置 `scenario_states` 的 `stage` 等并返回结果字典。
- `daily_tick(day: int, hub) -> void`：每个游戏日推进你的工程/项目状态机（工程推进可调用 `RuleEngine.daily_construction_step`）。
- `stress_drivers(hub, scenario_id: String) -> Array`：返回压力源 `[{"actors": ["id1"], "per_day": 3.0}]`，进入第一层压力系统。
- `npc_line(actor_id: String, hub) -> String`：玩家靠近该角色时说的**情境化开场白**（根据 stage/flags/隐情是否揭露动态返回，能极大提升真实感）。
- `promise_templates(actor_id: String, hub) -> Array`：该角色专属的承诺模板（见承诺结构）。

### C. 承诺结构（第三层 `promise_ledger.gd`）
字段：
- `actor_id`、`text`、`due_day`（到期游戏日）、可选 `public_circle`（食言时传播给该圈其它成员）。
- `condition`：条件字典，满足即判 `kept` 兑现。
- 可选 `fail_condition`：一旦满足**立即判 `broken` 违约**（即使还没到 `due_day`，例如承诺“绝不取缔夜市”对应 `{"kind": "flag", "key": "nm_banned", "value": true}`）。
- 可选 `on_kept_effects` / `on_broken_effects`：额外触发的声明式效果数组（标准信任/声誉惩罚已由 `SocietyHub` 自动执行，不必重复写）。

**支持的条件 `kind`（`contracts.gd`）**：
`all` (`items`)、`any` (`items`)、`not` (`item`)、`flag` (`key, value`)、`actor_stance` (`actor, value` ≥)、`actor_trust` (`actor, value` ≥)、`secret_revealed` (`actor, secret`)、`metric` (`metric`∈`budget/efficiency/integrity/audit_pressure/civic_trust/action_points/political_capital/public_prestige`, `value`, 可选 `compare`∈`gte/lte/gt/lt/eq`)、`day_gte`/`day_lte` (`value`)、`promise_status` (`promise_id, status`)。

### D. 新增声明式效果 `effects` 数组（`effects.gd` 统一执行）
每项 `{"type": ...}`，其中指向角色的 `actor` 字段支持具体 id、`"A"`/`"B"`（冲突槽位）或 `"ALL"`，也可用 `"actors": [...]` 列表：
- `"stance"` (`value, approach, reason`)、`"trust"` (`value, approach`)、`"affinity"` (`value`)、`"debt"` (`value, reason` 人情亏欠)、`"stress"` (`value`)、`"reveal_secret"` (`secret` 可选 id)、`"memory"` (`mtype, text, val, weight` 食言请给 weight≥4)
- `"metric"` (`metric, value` 增减数值，自动改 gov/persona/AP)、`"flag"` (`key, value`)、`"reputation"` (`tags` 声誉标签字典: `iron_will/gentle/rule_loyal/pragmatic/integrity/promise_keeper/promise_breaker/arrogant`)、`"budget"` (`value`)、`"promise_add"` (`promise`)、`"arc_flag"` (`key, value` — 特殊键 `epilogue`/`epilogue_tone`/`epilogue_positive` 会自动进入第四层离任结局卡片)、`"actor_present"` (`value` 布尔，人物是否留在街区，控制 3D 实体去留)、`"log"` (`category, title, text` 写入故事信箱)。

### E. 新增精写人物弧（第三层）
位置：`society/narrative/arcs/<arc_name>.gd`，实现 `arc_spec() -> Dictionary`。
- 顶层：`id, actor_id, title, stages`（非空数组）。
- 每幕：`id, title, intro, trigger`（条件字典；起始幕触发后弹出人物际遇卡）、`options` 数组。
- 每个 option：`id, label, approach, ap_cost(可选), cost(可选), req(可选条件字典), req_fail(可选提示), effects(效果数组), result_text, next`（下一幕 `id` 或 `"END"` / `"END_..."` 自定义结束分支）。

### F. 新增关系冲突模板（第三层涌现器）
位置：`society/narrative/dramas/<pack>.gd`，实现 `drama_templates() -> Array`。
每个模板：`{id, title, text, cooldown_days, options}`。
- `title` / `text` / 选项 `label` 支持占位符 `{A}`、`{B}`（两位当事人姓名）、`{A_stress}`、`{B_stance}`（实时数值）。
- 选项的 `effects` 中 `actor` 可直接写 `"A"` 或 `"B"`；`ab_relation`（数值）会调整两人彼此关系；`cost`/`ap_cost` 支持成本把关。

### G. 3D 世界构件映射（表现层扩展，位于 `society/bridge/society_bridge.gd`）
纯逻辑只通过 `hub.set_world_object(key, {"type": ..., ...})` 声明想看见什么，桥接器负责渲染成 `Geo` 合批的 `MeshInstance3D`：
- 已内置：`type="elevator"`（`stage`: `none|approved|construction|stalled|installed`，`progress` 0~1）、`type="night_stalls"`（`visible, purifier, crowd`）、`type="tailor_banner"`（`visible, reborn`）。
- 新增其它世界表现类型：在 `bridge` 的 `_on_state_changed` 分发里加一个独立 `_rebuild_<type>` 方法（其它 Agent 勿改旧方法逻辑），保持 FP 可见/TOP 隐藏以控制 Draw Call。

---

## 提交前自检清单
1. 新文件首行含 `# ref: GF10`（或 GF/PF 编号）。
2. 在插件目录新增的内容不需要改 `SocietyHub` 的显式清单；如果新增**非**默认目录下的文件或新 condition kind/effect type，才需要改 core（并补充测试）。
3. 跑通：
   - `godot --headless --path . res://tools/society_test.tscn` → `failed=0`
   - `godot --headless --path . res://tools/self_test.tscn` → `failed=0`
   - `powershell -ExecutionPolicy Bypass -File scripts/dev.ps1 check` → `ALL CHECKS PASSED`
