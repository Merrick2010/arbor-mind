# ArborMind

Godot 4 的分层状态机与行为树插件：纯节点搭建、路径式转移、共享黑板，附带检查器结构视图与运行时调试面板。

- 状态机与行为树各自独立可用，也可以互相嵌套
- 状态机支持多层嵌套、事件冒泡、把控制权交还父级的 `^` 转移、进入守卫、历史状态与并行区域
- 行为树支持响应式/记忆式两种语义、装饰器、表达式条件、效用选择与条件中止
- 黑板是普通资源，可在检查器里直接编辑，支持键声明表与类型校验
- 编辑器里能在检查器顶部看结构树，在调试器面板里改值、暂停、单步、下断点、回放时间线

## 环境要求

| 项目 | 要求 |
|:--|:--|
| Godot | 4.5 及以上（用到 `@abstract`） |
| 开发与验证环境 | `4.8.stable.official` |
| 脚本语言 | 仅 GDScript，无原生模块、无第三方依赖 |

## 安装

把 `addons/arbor_mind/` 整个目录复制到你项目的 `res://addons/` 下，然后在 **项目 → 项目设置 → 插件** 里勾选 ArborMind。

等价的 `project.godot` 配置：

```ini
[editor_plugins]

enabled=PackedStringArray("res://addons/arbor_mind/plugin.cfg")
```

首次打开项目后让编辑器完成一次导入（命令行下是 `godot --headless --path . --editor --quit`），否则 `--script` 模式下会报 `Could not find base class`。

## 状态机

状态机是普通节点，状态是它的直接子节点；**状态机本身也是状态**，所以可以层层嵌套。

```
Player (StateMachine)
├── Locomotion (StateMachine, is_initial = true)
│   ├── Idle (SMState 子类, is_initial = true)
│   ├── Move (SMState 子类)
│   └── Air  (SMState 子类)
└── Combat (StateMachine)
    ├── None   (is_initial = true)
    └── Attack (SMState 子类)
```

写一个状态，只要继承 `SMState` 并覆写需要的钩子：

```gdscript
class_name MoveState
extends SMState


func enter(from: SMState, _payload: Variant) -> void:
	var previous := "null" if from == null else from.get_state_path()
	print("进入 ", get_state_path(), "，来自 ", previous)


func tick(delta: float) -> void:
	pass
```

转移有四种写法，都走 `request_transition()`：

```gdscript
request_transition(&"Move")             # 同级：交给所在状态机
request_transition(&"Locomotion/Move")  # 相对路径：从所在状态机往下找
request_transition(&"/Combat/Attack")   # 绝对路径：从根机往下找
request_transition(&"^")                # 交还父级：退出当前所在这台状态机
```

转移不会立刻生效，而是排到**帧末**统一执行，并且只对变化的那一段做 exit / enter——共用的父状态不会重启。根状态机在 `_ready` 里自动 `start()` 并自行 tick，嵌套状态机由父级驱动，不会重复推进。

常用查询：`get_active_path()`、`get_active_leaf()`、`is_in(&"/Locomotion")`、`send_event()`。

## 行为树

行为树的根是 `BehaviorTree`，下面挂组合、装饰、叶子三类节点。状态码统一为 `SUCCESS` / `FAILURE` / `RUNNING`。

```
Enemy (BehaviorTree, actor = ../Body, tick_rate = 10)
└── Root (BTSelector, reactive = true)
    ├── Chase (BTSequence, reactive = true)
    │   ├── HasTarget (BTCondition, expression = "blackboard.get_value(\"has_target\", false)")
    │   └── ChaseAction
    └── Patrol
```

写一个动作叶子：

```gdscript
class_name ChaseAction
extends BTAction


@export var speed: float = 220.0


func tick(delta: float) -> BTNode.Status:
	var actor := get_actor() as Node2D
	actor.position = actor.position.move_toward(Vector2.ZERO, speed * delta)
	return BTNode.Status.RUNNING
```

条件叶子有两种写法：在检查器里填 `expression`（可直接用 `actor` 与 `blackboard` 两个变量），或者继承 `BTCondition` 覆写 `check()`：

```gdscript
class_name LowHealth
extends BTCondition


func check() -> bool:
	return int(get_blackboard().get_value("hp", 100)) < 30
```

组合节点只有三个：`BTSequence`、`BTSelector`、`BTParallel`。`reactive` 开关决定"记住续跑位置"还是"每帧从头重评"——打开 `reactive` 就是带守卫的响应式版本，不需要另换一种节点类型。

装饰器五种：`BTInverter`、`BTFailer`、`BTRepeater`、`BTRetry`、`BTCooldown`。

## 把两者结合起来

两个方向都支持，组合方式就是普通节点嵌套：

| 方向 | 节点 | 用途 |
|:--|:--|:--|
| 状态里挂树 | `BTState extends SMState` | 进入状态就跑一棵树，树结束（`SUCCESS` / `FAILURE`）时按配置的目标转移 |
| 树里挂状态机 | `BTSubStateMachine extends BTNode` | 树的一个分支交给子状态机跑，走到 `done_path` 判成功、`fail_path` 判失败 |

```gdscript
# BTState：success_target / failure_target 填目标路径，留空表示停留
# BTSubStateMachine：done_path / fail_path 填子状态机里的路径
```

## 黑板

`Blackboard` 是一个 `Resource`，键用 `/` 表示层级：

```gdscript
var board := Blackboard.new()
board.set_value("player/hp", 100)
board.get_value("player/hp")             # 100
board.has_value("player/mp")             # false
```

因为 `board_content` 是 `@export` 的，可以直接在检查器里编辑字典；状态机与行为树都有 `blackboard` 槽位，下发后子状态、子机、叶子节点都能取到同一份数据。

## 编辑器里能做什么

- **结构视图**：选中状态机或行为树，检查器顶部出现「结构」树，带类型图标、激活路径与运行状态（运行中才有）。点击某一行会跳到对应节点。
- **配置警告**：缺初始状态、`state_id` 重复、组合节点没有子节点、`BTState` 没挂树等问题会在场景树里标黄三角，并在检查器里列出文字说明。
- **新建脚本模板**：启用插件后，「新建脚本」对话框里为 `SMState`、`BTNode`、`BTAction`、`BTCondition`、`BTDecorator`、`BTComposite` 六个基类提供空覆写模板，选中即生成带文档注释的骨架。
- **调试面板**（需要 F5 带调试运行）：底部「调试器」面板新增 `ArborMind` 标签页，分「结构 / 节点图 / 问题 / 对比 / 时间线」五页——结构页看实时层级与状态码并按类型改写黑板值，节点页把同一棵树画成节点图，问题页集中列出配置警告与拒绝转移，对比页同屏对照所有实例，时间线页保留最近的转移与收尾记录并支持监视表达式；右侧可以改黑板数值、发起转移、开关行为树、暂停、单步、求值表达式。

## 运行内置自检

```bash
# 首次先让编辑器导入一次
godot --headless --path . --editor --quit

godot --headless --path . --script res://tests/fsm_selftest.gd                # 状态机 42 项
godot --headless --path . --script res://tests/bt_selftest.gd                 # 行为树 63 项
godot --headless --path . --script res://tests/debug_selftest.gd              # 调试数据层 79 项
godot --headless --path . --script res://tests/blackboard_selftest.gd         # 黑板 39 项
godot --headless --path . --script res://tests/editor_structure_selftest.gd   # 结构视图 38 项
godot --headless --path . --script res://tests/debug_graph_selftest.gd        # 节点图 49 项
godot --headless --path . --script res://tests/debug_timeline_selftest.gd     # 时间线 11 项
godot --headless --path . --script res://tests/debug_compare_selftest.gd      # 对比与类型化编辑 16 项
godot --headless --path . --script res://tests/templates_selftest.gd          # 模板 44 项
```

两个演示场景：

```bash
godot --headless --path . --fixed-fps 60 --quit-after 400 res://demo/hsm_demo.tscn
godot --headless --path . --fixed-fps 60 --quit-after 400 res://demo/bt_demo/bt_demo.tscn
```

`--quit-after` 需要配 `--fixed-fps`，否则无头模式下时间几乎不前进，看不到状态切换。

## 目录结构

```
addons/arbor_mind/
├── arbor_mind.gd              # EditorPlugin 入口：注册调试器与检查器插件
├── plugin.cfg
├── icon.png
├── nodes/
│   ├── state_machine/         # SMState、StateMachine
│   ├── behave_tree/           # 行为树根节点与节点基类
│   │   ├── composites/        # 顺序 / 选择 / 并行
│   │   ├── decorators/        # 反相、失败、重复、重试、冷却
│   │   └── leaves/            # 动作与条件
│   └── integration/           # BTState、BTSubStateMachine
├── resources/blackboard.gd    # Blackboard
├── editor/                    # 检查器结构视图与配置检查、模板复制
├── script_templates/          # 新建脚本模板（启用时复制到 res://script_templates/）
├── debug/                     # 运行时调试中枢、编辑器面板
└── icons/                     # 节点图标与来源说明（NOTICE.md）

demo/                          # 状态机演示、行为树演示
tests/                         # 九套无头自检
usage.md                       # 完整使用文档
```

## 已知限制

- 结构视图不会自动刷新，切走再切回来或点「刷新」才会重建。
- 调试面板只在编辑器 F5 调试运行时有效，导出的正式包不会启用。
- 结构视图只读节点属性，不调用实例方法，因此不依赖 `@tool`；但场景树里的黄三角要求节点脚本自己标 `@tool`（内置节点已标好）。
- 节点图按快照自动排布（从左往右展开），可自由缩放平移，但不会保存布局。

## 文档

- [使用文档](usage.md)：安装与启用、黑板、状态机、行为树、组合方式、编辑器操作、运行时调试、API 速查
- [图标来源](addons/arbor_mind/icons/NOTICE.md)

## 致谢与许可

- 代码以 [MIT 协议](LICENSE)发布，Copyright (c) 2026 Merrick。
- 行为树图标取自 [beehave](https://github.com/bitbrain/beehave)（MIT，Copyright (c) 2023 bitbrain），状态机相关图标为本项目手绘，明细见 [NOTICE.md](addons/arbor_mind/icons/NOTICE.md)。
