# ArborMind 使用文档

ArborMind 是 Godot 4 的分层状态机与行为树插件，能力全部由普通节点提供。状态机管「现在处于哪种模式」，行为树管「在这个模式里该做什么」。两套系统可以单独使用，也可以互相嵌套：状态里跑一棵树，树里跑一台状态机。本文覆盖安装、黑板、两套系统的用法与 API、组合方式、编辑器操作和运行时调试。

## 目录

1. [概览](#1-概览)
2. [安装与启用](#2-安装与启用)
3. [黑板](#3-黑板)
4. [状态机](#4-状态机)
5. [行为树](#5-行为树)
6. [状态机与行为树结合](#6-状态机与行为树结合)
7. [在编辑器里使用](#7-在编辑器里使用)
8. [调试](#8-调试)
9. [性能与实践建议](#9-性能与实践建议)
10. [常见问题与限制](#10-常见问题与限制)
11. [API 速查](#11-api-速查)

---

## 1. 概览

`StateMachine` 管模式切换，`BehaviorTree` 管单个模式内部的决策，两者共享一个 `Blackboard`（黑板）。场景里可以只放一套，也可以同时放。

| 需求 | 选择 |
| --- | --- |
| 角色有明确的几种模式，模式之间迁移清晰 | 状态机 |
| 某个模式内部要按条件做一串判断 | 行为树 |
| 一个模式内部复杂到需要一棵决策树 | 状态机里挂行为树（`BTState`） |
| 一段决策里要等一个小流程走完 | 行为树里挂状态机（`BTSubStateMachine`） |

`StateMachine` 继承 `SMState`，所以状态机本身就是一个状态，可以放进另一台状态机。层级没有上限，扁平状态机是深度为 1 的特例。

| 类 | 文件 | 职责 |
| --- | --- | --- |
| `SMState` | `nodes/state_machine/sm_state.gd` | 状态基类（抽象），定义生命周期钩子 |
| `StateMachine` | `nodes/state_machine/state_machine.gd` | 状态机，同时是一种状态 |
| `Blackboard` / `BlackboardEntry` | `resources/blackboard.gd`、`resources/blackboard_entry.gd` | 键值数据容器与键声明 |
| `BTNode` | `nodes/behave_tree/bt_node.gd` | 行为树节点基类（抽象），定义状态码与中止属性 |
| `BehaviorTree` | `nodes/behave_tree/behavior_tree.gd` | 行为树根节点，按频率驱动整棵树 |
| `BTSequence` / `BTSelector` / `BTParallel` | `nodes/behave_tree/composites/` | 组合节点 |
| `BTUtilitySelector` | `nodes/behave_tree/composites/bt_utility_selector.gd` | 按分数竞争子节点的组合节点 |
| `BTAction` / `BTCondition` | `nodes/behave_tree/leaves/` | 动作与条件叶子 |
| `BTDecorator` 及九种装饰器 | `nodes/behave_tree/decorators/` | 单子节点包装：反转、重试、冷却、限时等 |
| `BTState` / `BTSubStateMachine` | `nodes/integration/` | 状态里跑树、树里跑状态机 |
| `ArborMindStructure` | `editor/arbor_mind_structure.gd` | 结构视图与配置检查的纯函数 |
| `ArborMindDebug` | `debug/arbor_mind_debug.gd` | 运行时调试中枢，只在带调试器运行时创建 |

命名约定：状态机相关类统一加 `SM` 前缀，避免和项目里的 `State` 之类重名；`StateMachine` 是唯一入口，不加前缀；`Blackboard` 同时服务两边，也不加前缀。

## 2. 安装与启用

| 项目 | 要求 |
| --- | --- |
| Godot | 4.5 及以上（用到 `@abstract`） |
| 开发与验证环境 | `4.8.stable.official` |
| 语言与依赖 | 仅 GDScript，无原生模块，无第三方依赖 |

把整个 `addons/arbor_mind/` 复制到项目的 `res://addons/` 下，内部结构保持不变：

```
res://addons/arbor_mind/
├── arbor_mind.gd              # EditorPlugin 入口
├── plugin.cfg
├── icon.png
├── nodes/
│   ├── state_machine/         # SMState、StateMachine
│   ├── behave_tree/           # 根节点与节点基类
│   │   ├── composites/        # 顺序、选择、并行、效用选择
│   │   ├── decorators/        # 装饰基类与九种装饰器
│   │   └── leaves/            # 动作与条件
│   └── integration/           # BTState、BTSubStateMachine
├── editor/                    # 检查器结构视图、配置检查、模板复制
├── script_templates/          # 新建脚本模板（启用时复制到 res://script_templates/）
├── debug/                     # 调试中枢、调试器插件、面板、节点图
└── resources/                 # Blackboard、BlackboardEntry
```

`integration/` 同时依赖两边，只用一套可以整个删掉。`editor/` 只在编辑器里生效；`debug/` 里除 `arbor_mind_debug.gd` 外都是编辑器侧脚本。

启用方式：**项目 → 项目设置 → 插件**，勾选 ArborMind。等价的 `project.godot` 配置：

```ini
[editor_plugins]

enabled=PackedStringArray("res://addons/arbor_mind/plugin.cfg")
```

插件入口 `arbor_mind.gd` 注册调试器面板与检查器结构视图，并把新建脚本模板复制到项目的 `res://script_templates/`（只补缺失文件，不覆盖已有文件，见 7.7）。状态机、行为树、黑板的运行时能力不依赖插件；不启用插件时它们照常工作，只是没有结构视图、调试标签页和脚本模板。

确认加载成功：

```bash
godot --headless --path . --editor --quit --verbose 2>&1 | grep -i arbor
```

输出里有 `Loading resource: res://addons/arbor_mind/arbor_mind.gd` 即为成功。

新增脚本后 `.godot/` 里的全局类缓存不会立刻更新。命令行跑脚本前先让编辑器导入一次，否则报 `Could not find base class "BTAction"`：

```bash
godot --headless --path . --editor --quit
```

仓库自带演示场景 `demo/hsm_demo.tscn`、`demo/bt_demo/bt_demo.tscn`，以及 `tests/` 下九个自检脚本（见 8.2）。

## 3. 黑板

### 3.1 作用

状态和行为树要读同一份数据：血量、目标、冷却。黑板就是这块共享内存，键用 `/` 分层。

```gdscript
var board := Blackboard.new()

board.set_value("player/hp", 100)      # 等价于 board_content["player"]["hp"] = 100
board.set_value("player/pos/x", 3.5)   # 缺失的中间层自动建成字典

board.get_value("player/hp")           # 100
board.get_value("player/pos/x")        # 3.5
board.get_value("player/mp", 50)       # 50，路径不存在时返回默认值
board.has_value("player/hp")           # true
```

`set_value()` 返回 `bool`：路径为空，或写入违反声明表（见 3.5）时返回 `false` 且不写入。

### 3.2 API

| 成员 | 说明 |
| --- | --- |
| `Blackboard.new(initial_content := {})` | 可传入初始数据 |
| `set_value(path: String, value) -> bool` | 写入，缺失层级自动创建 |
| `get_value(path: String, default_value := null) -> Variant` | 读取；任一层不是字典或缺少键都返回默认值 |
| `has_value(path: String) -> bool` | 路径是否存在 |
| `erase_value(path: String) -> void` | 删除，不存在时静默返回 |
| `clear_all() -> void` | 清空 |
| `find_entry(path: String) -> BlackboardEntry` | 取该键的声明项，未声明返回 `null` |
| `fill_defaults() -> void` | 按声明表补齐缺失的默认值 |
| `validate() -> PackedStringArray` | 返回声明表的问题清单 |
| `get_int` / `get_float` / `get_bool` / `get_string` / `get_vector2` | 带类型的读取，第二个参数是默认值 |
| `board_content: Dictionary[String, Variant]` | 底层数据，可直接访问，也能在检查器里编辑 |

路径分隔符是 `/`，空段被忽略，`"a//b"` 等价于 `"a/b"`。

### 3.3 使用注意

**黑板是资源，不是单例。** `@export var blackboard: Blackboard` 指向同一个 `.tres` 时，所有引用共享同一份 `board_content`。多个敌人各自持有时要复制：

```gdscript
func _ready() -> void:
	# 每个敌人一份独立数据，避免互相串血。
	blackboard = blackboard.duplicate(true)
```

**别把运行时数据存回 `.tres`。** 编辑器里保存的内容是初始值，运行时改动留在内存里，不要用 `ResourceSaver.save()` 写回磁盘。

**`tree.blackboard` 在 `_ready` 之前可能是 `null`。** 统一用 `get_blackboard()`，它首次访问时创建：

```gdscript
# 错误：_ready 之前是 null
tree.blackboard.set_value("hp", 10)

# 正确
tree.get_blackboard().set_value("hp", 10)
```

### 3.4 检查器编辑

`board_content` 是导出属性，黑板可以当普通资源在检查器里编辑：

1. 在 `BehaviorTree` 或 `StateMachine` 的 `blackboard` 槽上点「新建 Blackboard」，得到一个内嵌资源。
2. 展开 `Board Content`，点「添加元素」，先填键名（字符串），再选值类型并填值。
3. 需要分层时把值类型选成 `Dictionary`，再往里继续加键。

检查器里编出来的结构与这两行等价：

```gdscript
board.set_value("player/hp", 100)
board.set_value("player/name", "hero")
```

三个注意点：

- 键必须是字符串。`Dictionary[String, Variant]` 的键类型是 `String`，数字键保存时报类型错误。
- 值类型要手动选。值声明为 `Variant`，检查器里默认 `null`，选好 `int` / `float` / `bool` / `String` / `Dictionary` 才能填。
- 改的是资源本身。同一个 `.tres` 被多个节点引用时，改一处等于改全部。

运行中改值走调试面板（见 8.12），不需要保存场景。

### 3.5 声明表与类型校验

给键声明类型和默认值，写入类型不符的值会被拒绝：

```gdscript
var entry := BlackboardEntry.new()
entry.key = "player/hp"
entry.default_value = 100
entry.description = "当前血量"

board.entries.append(entry)
board.strict = true
```

- `strict = true`（默认）：`set_value()` 检查声明项，类型不符时返回 `false`、不写入，并 `push_warning`。
- 读取未声明的键只在第一次警告，避免刷屏。
- 声明表为空时不做类型校验，行为与普通字典一致。
- `validate()` 报告重复键（`键 %s 被重复声明。`）和默认值类型不符（`键 %s 期望 %s，实际是 %s。`）。编辑器里的黄三角和调试面板的「问题」页都读这份结果。
- 需要确定类型时用 `get_int()` 这类读取，避免自己写 `int(board.get_value(...))`。

## 4. 状态机

### 4.1 模型：状态机也是状态

```
StateMachine (extends SMState)
    ├── Idle (SMState)
    ├── Move (SMState)
    └── Locomotion (StateMachine, is_initial)
            ├── Walk (SMState, is_initial)
            └── Run  (SMState)
```

`StateMachine` 继承 `SMState`，任何能放状态的位置都能放状态机。分层状态机因此不需要第二套 API：扁平状态机是深度为 1 的特例。

由此得到两个直接结果：

- 切进 `Locomotion` 时自动进入它的初始子状态 `Walk`，外部只需请求一次转移。
- `Walk` 切到 `Run` 是兄弟切换，`Locomotion` 的 `enter` / `exit` 不会被重复调用（见 4.9）。

### 4.2 最小例子（代码）

```gdscript
extends Node2D


func _ready() -> void:
	var machine := StateMachine.new()
	machine.name = "Player"

	var idle := DemoState.new()
	idle.name = "Idle"
	idle.is_initial = true

	var attack := DemoState.new()
	attack.name = "Attack"

	machine.add_child(idle)
	machine.add_child(attack)
	add_child(machine)   # 入树触发 _ready → 自动 start()
```

- 先搭好子节点再 `add_child(machine)`，`_ready` 里统一收集子状态并启动。
- 代码里创建的状态把 `name` 赋值即可当 `state_id` 用（见 4.4）。

### 4.3 最小例子（场景）

```
Player (Node2D, script=state_machine.gd, auto_start=true)
├── Idle   (Node, script=demo_state.gd, is_initial=true)
├── Move   (Node, script=demo_state.gd)
└── Combat (Node, script=state_machine.gd)      ← 嵌套状态机
        ├── None   (Node, script=demo_state.gd, is_initial=true)
        └── Attack (Node, script=demo_state.gd)
```

- 只有根状态机设 `auto_start = true`。嵌套状态机的 `auto_start` 被忽略，它们跟着父机走。
- 嵌套状态机入树后会自动 `set_process(false)` 与 `set_physics_process(false)`，不会重复 tick。

### 4.4 状态标识

```gdscript
## 本机内的唯一标识。[br]
## 留空时取节点名。
@export var state_id: StringName = &""
```

- 留空时用节点名（`Name` → `&"Name"`）。
- 需要重命名节点又不想改代码里的路径时，填 `state_id`。
- 同一台状态机内 `state_id` 重复会 `push_error` 并忽略后一个。
- 标识建议用 ASCII（`Idle`、`Attack`）。`state_id` 会成为路径的一段，中文路径在日志里不好读。

`get_state_id()` 返回最终生效的标识，`get_state_path()` 返回从根机到该状态的完整路径：

```gdscript
get_state_path()   # "/Player/Combat/Attack"
```

不叫 `get_path()` 是因为 `Node.get_path()` 已经存在，重名会编译失败（`The function signature doesn't match the parent`）。

### 4.5 生命周期

| 钩子 | 调用时机 | 参数 |
| --- | --- | --- |
| `enter(from, payload)` | 进入该状态 | `from`：同层上一个状态，首次进入为 `null`；`payload`：转移时携带的数据 |
| `exit(to, reason)` | 离开该状态 | `to`：同层下一个状态，整体退出为 `null`；`reason`：转移目标或 `&"stop"` |
| `tick(delta)` | 每个逻辑帧 | 激活链上每个状态都会被调用 |
| `physics_tick(delta)` | 每个物理帧 | 同上 |
| `handle_event(event, payload)` | `send_event()` 时 | 返回 `true` 表示已消费 |

被跳过的中间层不触发 `enter` / `exit`。`/Player/Locomotion/Walk` 切到 `/Player/Locomotion/Run` 时，只有 `Walk.exit()` 与 `Run.enter()` 被调用。

`reason` 的取值：正常转移时是目标路径（如 `&"/Combat/Attack"`），启动时是 `&"start"`，整体退出时是 `&"stop"`。

### 4.6 启动与停止

```gdscript
machine.start()    # 进入初始子状态
machine.stop()     # 退出整条激活链，回到未启动状态
machine.start()    # 可以再次启动
```

- `start()` 已启动时 `push_warning` 并忽略。
- `start()` 没有子状态或没有初始状态时 `push_error`。
- `stop()` 不发 `state_changed`，退出顺序从叶子到根。
- `stop()` 清空待执行队列，并重置所有嵌套状态机。
- `stop()` 之后 `get_active_state()` 返回 `null`，`get_active_path()` 返回 `""`。

子状态的收集只在 `_ready` 发生一次。运行时动态加进来的状态不会被自动收集，状态结构应当保持静态，或整台机器重建。

### 4.7 转移目标的写法

转移一律通过 `request_transition()` 发起：

```gdscript
request_transition(&"Run")                    # 单名：从当前所在机器逐级向上找
request_transition(&"Locomotion/Run")         # 相对：从请求所在机器往下解析
request_transition(&"/Player/Combat/Attack")  # 绝对：从根机往下解析
request_transition(&"^")                      # 交还父机
```

| 写法 | 解析起点 | 典型用途 |
| --- | --- | --- |
| `&"Run"` | 请求者所在机器，找不到就向上冒泡 | 同层兄弟切换 |
| `&"Locomotion/Run"` | 请求者所在机器 | 往下钻进子机 |
| `&"/Player/Combat/Attack"` | 根状态机的子级（根机名可写可不写） | 跨层跳转，比如从任何位置进战斗 |
| `&"^"` | 退出当前所在的机器 | 子流程结束后回到上一层 |

绝对路径开头的根机名可以省略，`&"/Player/Combat/Attack"` 与 `&"/Combat/Attack"` 等价。后者不依赖根节点名字，改名时更稳。

`&"^"` 不是「回到上一个状态」，而是退出当前所在的机器，把控制权交还父机，父机切到自己的 `is_initial` 子状态：

```
Player
├── Locomotion (is_initial)
│   └── Idle (is_initial)
└── Combat
    ├── None (is_initial)
    └── Attack        ← 在这里请求 &"^"
```

结果退出整个 `Combat`，回到 `Player` 的初始分支 `Locomotion/Idle`。攻击动画放完回到移动就是这种写法。

只在 `Combat` 内部收尾（攻击完回到 `None`，仍然处于战斗）用单名：

```gdscript
request_transition(&"None")
```

单名从当前所在的 `Combat` 开始找，不会跳出这一层。找不到时继续向上冒泡：在 `/Player/Locomotion/Walk` 里请求 `&"Move"`，先在 `Locomotion` 里找，找不到再去 `Player` 里找。

带数据转移：

```gdscript
request_transition(&"Hurt", {"damage": 12})
```

`payload` 原样传给 `enter(from, payload)`。

### 4.8 转移时序

请求只入队，不立即执行。真正执行发生在本次 `advance()` 的末尾：

```
advance(delta)
├── _transitions_this_frame = 0
├── _tick_chain(delta)     ← 所有状态 tick，期间收集 request_transition
└── _flush_pending()       ← 依次执行排队的转移
```

这样保证两件事：

1. 同一帧内多个状态请求转移时执行顺序稳定，先进先出。
2. 状态在 `tick` 里切换自己时不会在 tick 中途改变激活链，避免遍历到一半数组变化。

`_flush_pending()` 是 while 循环。转移过程中新产生的请求（比如 `enter` 里又请求转移）在同一帧继续执行，直到队列为空或达到上限：

```gdscript
@export var max_transitions_per_frame: int = 8
```

单帧转移超过 8 次会 `push_warning` 并丢弃剩余请求。开场直接跨三层的场景可以把值调大。

路径解析失败时发信号，`message` 说明原因（`未找到同名状态`、`绝对路径无法解析`、`根状态机没有上级可移交` 等）：

```gdscript
signal transition_rejected(target: StringName, message: String)

machine.transition_rejected.connect(
	func(target: StringName, message: String) -> void:
		push_error("转移失败 %s：%s" % [target, message])
)
```

### 4.9 公共祖先切换

切换只处理变了的那一段，共用祖先既 `exit` 也不重新 `enter`。

`/Player/Locomotion/Walk` → `/Player/Locomotion/Run`：

```
旧链：Player → Locomotion → Walk
新链：Player → Locomotion → Run
公共前缀：Player、Locomotion
实际动作：Walk.exit() → Run.enter()
```

`/Player/Locomotion/Walk` → `/Player/Combat/Attack`：

```
公共前缀：Player
实际动作：Walk.exit() → Locomotion.exit() → Combat.enter() → Attack.enter()
```

退出从深到浅，进入从浅到深。目标本身是状态机时（`&"/Combat"`），进入时会补上它的初始子状态 `None`；目标直接指向机器内部的状态时（`&"/Combat/Attack"`），直接进入 `Attack`，不会先进一次 `None`，但 `Combat.enter()` 仍会被调用。

### 4.10 链式 tick

`tick` 发给整条激活链，父先子后：

```
Player.tick()
└── Locomotion.tick()
    └── Walk.tick()
```

父状态适合做整机级的处理（导航、朝向、共享计时器），子状态只关心自己的细节。只想让叶子响应时在父状态的 `tick` 里提前返回：

```gdscript
func tick(delta: float) -> void:
	var machine := self as StateMachine
	if machine != null and machine.get_active_state() != null:
		return   # 自己还有激活的子状态，本帧不处理
	# 叶子逻辑
```

### 4.11 逻辑帧与物理帧

根状态机同时注册了 `_process` 与 `_physics_process`：

```gdscript
func _process(delta: float) -> void:
	advance(delta)

func _physics_process(delta: float) -> void:
	advance_physics(delta)
```

两个都跑。角色移动通常放在物理帧里，把逻辑帧关掉即可：

```gdscript
machine.set_process(false)   # 只用物理帧驱动
```

嵌套状态机的这两个开关会被自动关掉，tick 由根机统一下发。

手动驱动（回合制、编辑器工具、测试）：

```gdscript
machine.set_process(false)
machine.set_physics_process(false)

machine.advance(1.0 / 60.0)          # 逻辑帧
machine.advance_physics(1.0 / 60.0)  # 物理帧
```

### 4.12 事件

事件用于广播而不是定向转移，比如受击、听见声音：

```gdscript
machine.send_event(&"damaged", {"amount": 5})
```

分发从叶子往根冒泡，第一个 `handle_event()` 返回 `true` 的状态终止传播：

```gdscript
func handle_event(event: StringName, payload: Variant) -> bool:
	if event == &"damaged":
		# 只有 Idle / Move 会被打断，Attack 里的硬直不受影响。
		request_transition(&"Hurt", payload)
		return true
	return false   # 不消费，继续向父状态冒泡
```

### 4.13 黑板下发

```gdscript
machine.set_blackboard(board)
```

黑板递归下发给所有子状态与子状态机，子状态通过 `get_blackboard()` 取用。在把机器加入场景树之前调用最省事。

也可以在检查器里给根机的 `blackboard` 赋值，`_ready()` 与 `start()` 会把它下发下去。代码里已经调用过 `set_blackboard()` 的以代码为准：仅在机器还没有黑板时才采用检查器里的值。

### 4.14 转移守卫

给目标状态加一个表达式，条件不成立就放弃这次转移：

```gdscript
# 状态节点上
@export_multiline var guard_expression: String
```

```text
blackboard.get_value("stamina", 100) > 10
```

- 守卫检查的是将要进入的整条链，任一环返回 `false` 就整体不切换，现有状态不动。
- 失败通过 `transition_rejected(target, 「守卫未通过：/Machine/Combat/Attack」)` 上报，调试面板「问题」页同样能看到。
- 不用表达式时覆写 `can_enter(from: SMState, payload: Variant) -> bool`。
- 表达式里的变量：`from`、`to`、`blackboard`、`payload`。

守卫在退出旧状态之前执行，被拒绝的转移不会留下半截 `exit`。

### 4.15 历史状态

状态机被重新进入时，可以回到上次离开的位置而不是 `is_initial`：

```text
history_mode = NONE / SHALLOW / DEEP
```

- `NONE`（默认）：每次进入都从 `is_initial` 开始。
- `SHALLOW`：记住直接子状态。
- `DEEP`：记住整条激活链，包括子机里的子状态。
- `&"^"` 的行为不变，仍然回父机的 `is_initial`；要利用历史就改写为进入该子机。
- `clear_history()` 手动清空。历史状态已被删除时自动回退到 `is_initial`。
- `get_restore_child()` 返回下次启动要进入的子状态，`get_restore_chain()` 返回对应的整条链，调试时用得上。

### 4.16 并行区域

一台状态机可以同时激活多个直接子状态，每个子状态是一个独立区域：

```gdscript
machine.parallel = true
```

```text
Parallel
├─ Combat    区域一：Idle / Attack
└─ Defense   区域二：Guard / Dodge
```

- 启动后所有区域同时进入，路径用 `|` 拼接：`/Parallel/Combat/Idle|/Parallel/Defense/Guard`。
- `is_initial` 不参与并行机的启动，所有区域直接进入，编辑器不会因此报黄三角。
- 区域内的转移写 `&"Combat/Attack"`。只写单名 `&"Attack"` 时只在这一条区域链上冒泡，不会跨到别的区域。
- `&"^"` 只重置所在区域，其他区域保持原样。
- `send_event()` 广播给所有区域，任一区域消费就返回 `true`。
- tick 按子节点顺序依次驱动各区域，`stop()` 时反向退出。
- 并行机忽略 `history_mode`，区域重新进入时一律回到自己的 `is_initial`。
- 调试面板里各区域照常展开高亮，节点图把同一层的区域并排画。

### 4.17 查询

```gdscript
machine.get_active_state()    # 直接子状态
machine.get_active_leaf()     # 最深叶子，会一路下钻进非空的状态机
machine.get_active_path()     # "/Player/Locomotion/Walk"，未启动为 ""
machine.is_in(&"/Locomotion") # true，前缀匹配
machine.get_child_state(&"Idle")
machine.get_child_states()    # 全部直接子状态
machine.has_children()
machine.get_root_machine()
```

`is_in()` 两种写法都认，`/Locomotion` 与 `/Player/Locomotion` 都能命中 `/Player/Locomotion/Walk`。

`get_active_leaf()` 会穿过嵌套状态机，遇到没有激活子状态的状态机就停在它自己身上；只有整台机器没启动时才返回 `null`。

并行机用 `get_active_states()` 取全部区域的激活状态：

```gdscript
machine.get_active_states()   # [Combat/Attack, Defense/Guard]，未启动为空数组
machine.get_active_path()     # "/Player/Combat/Attack|/Player/Defense/Guard"
```

### 4.18 API

`SMState`（抽象基类）

| 成员 | 类型 | 说明 |
| --- | --- | --- |
| `state_id` | `@export StringName` | 本机内唯一标识，留空取节点名 |
| `is_initial` | `@export bool` | 是否为所属机器的初始状态 |
| `guard_expression` | `@export String`（多行） | 进入守卫表达式，见 4.14 |
| `get_state_id()` | `StringName` | 最终生效的标识 |
| `get_machine()` | `StateMachine` | 所属状态机，根机为 `null` |
| `get_state_path()` | `String` | 从根机开始的完整路径 |
| `get_blackboard()` | `Blackboard` | 黑板，未下发为 `null` |
| `request_transition(target, payload := null)` | `void` | 请求转移，入队 |
| `can_enter(from, payload)` | `bool` | 可覆写，返回是否允许进入 |
| `enter(from, payload)` / `exit(to, reason)` | `void` | 可覆写 |
| `tick(delta)` / `physics_tick(delta)` | `void` | 可覆写 |
| `handle_event(event, payload)` | `bool` | 可覆写，返回是否消费 |

`StateMachine`

| 成员 | 类型 | 说明 |
| --- | --- | --- |
| `state_changed(from, to, reason)` | 信号 | 直接子状态切换完成 |
| `transition_rejected(target, message)` | 信号 | 转移无法解析或被守卫拒绝 |
| `auto_start` | `@export bool`，默认 `true` | 入树自动启动，只有根机需要 |
| `max_transitions_per_frame` | `@export int`，默认 `8` | 单帧转移上限 |
| `blackboard` | `@export Blackboard` | 共享黑板，子状态自动继承 |
| `history_mode` | `@export HistoryMode` | `NONE` / `SHALLOW` / `DEEP` |
| `parallel` | `@export bool` | 并行模式，所有直接子状态同时激活 |
| `start()` / `stop()` | `void` | 启动 / 整体退出 |
| `advance(delta)` / `advance_physics(delta)` | `void` | 手动推进一帧 |
| `flush_transitions()` | `void` | 立即执行队列 |
| `get_active_state()` / `get_active_leaf()` | `SMState` | 当前状态 / 最深叶子；并行时取第一个区域 |
| `get_active_states()` | `Array[SMState]` | 全部激活状态，单链时长度为 1 |
| `get_active_path()` | `String` | 叶子路径，并行时按区域用竖线拼接 |
| `get_child_state(id)` / `get_child_states()` | `SMState` / `Array[SMState]` | 直接子状态 |
| `get_initial_child()` | `SMState` | 初始子状态，没有 `is_initial` 时回退第一个并警告 |
| `get_restore_child()` / `get_restore_chain()` | `SMState` / `Array[SMState]` | 历史恢复目标 |
| `clear_history()` | `void` | 清空历史状态 |
| `has_children()` / `get_root_machine()` | `bool` / `StateMachine` | 是否已收集子状态 / 最顶层状态机 |
| `is_in(path)` | `bool` | 当前叶子是否在路径之下 |
| `send_event(event, payload := null)` | `bool` | 自下而上分发事件 |
| `set_blackboard(value)` | `void` | 递归下发黑板 |
| `set_debug_paused(value)` / `is_debug_paused()` | `void` / `bool` | 调试暂停，`advance()` 会直接返回 |

## 5. 行为树

### 5.1 模型：状态码与单次 tick

每个节点只做一件事：返回一个状态码。

```gdscript
enum Status { SUCCESS, FAILURE, RUNNING }
```

- 状态码只定义在 `BTNode` 里，全局写 `BTNode.Status.RUNNING`。
- `tick(delta) -> Status` 是唯一执行入口。
- 持续执行的动作（追击、播放动画）返回 `RUNNING`，父节点下一帧继续驱动它。
- `actor`（谁在执行）由树持有，节点通过 `get_actor()` 取，不逐层传参。

### 5.2 最小例子

```gdscript
extends BTAction


## 追击目标，直到贴脸。
func tick(delta: float) -> BTNode.Status:
	var actor := get_actor()
	var target := get_blackboard().get_value("target_position", null)
	if target == null:
		return BTNode.Status.FAILURE
	actor.position = actor.position.move_toward(target, 200.0 * delta)
	if actor.position.distance_to(target) < 4.0:
		return BTNode.Status.SUCCESS
	return BTNode.Status.RUNNING
```

配套场景：

```
Enemy (CharacterBody2D)
└── Tree (Node, script=behavior_tree.gd, actor=.., tick_rate=10)
    └── Root (Selector, reactive=true)
        ├── Chase (Sequence, reactive=true)
        │   ├── HasTarget (Condition, expression="blackboard.get_value(\"has_target\", false)")
        │   └── ChaseAction (Action, script=chase.gd)
        └── Patrol (Action, script=patrol.gd)
```

### 5.3 根节点 BehaviorTree

| 属性 | 类型 | 默认 | 说明 |
| --- | --- | --- | --- |
| `actor` | `@export Node` | `null` | 执行者，节点通过 `get_actor()` 取 |
| `blackboard` | `@export Blackboard` | `null` | 为空时自动新建 |
| `enabled` | `@export bool` | `true` | 关闭后 `advance()` 直接返回 |
| `tick_rate` | `@export float` | `10.0` | Hz，`0` 表示每帧都跑 |
| `process_thread` | `@export ProcessThread` | `IDLE` | `IDLE` / `PHYSICS` / `MANUAL` |

默认 10Hz：AI 决策通常不需要 60Hz，0.1 秒一次足够，帧率波动也不影响行为节奏。需要更灵敏调到 20，需要更省降到 5。

`tick_rate` 是累积而不是节流。`advance()` 把时间累加到 `_accumulator`，每满 `1.0 / tick_rate` 执行一次 `run_once(interval)`，所以一帧内可能跑多次（掉帧补偿），也可能一次都不跑。叶子收到的 `delta` 是 tick 间隔而不是原始帧 delta，`200.0 * delta` 这类写法在 10Hz 下就是 0.1 秒的位移。

| `process_thread` | 行为 |
| --- | --- |
| `IDLE` | `_process` 里驱动，跟随渲染帧 |
| `PHYSICS` | `_physics_process` 里驱动，跟随固定物理帧，与移动同步 |
| `MANUAL` | 不自动驱动，只能手动调 `advance()` |

`get_parent() is SMState` 时自动关闭自驱。树挂在 `BTState` 下时由状态机统一驱动，避免同一棵树被 tick 两次。

```gdscript
tree.advance(delta)          # 按 tick_rate 累积推进
tree.run_once(delta)         # 立刻执行一次，忽略频率
tree.interrupt()             # 中断整棵树，状态码置 FAILURE
tree.restart()               # 重置，下一次从头开始
tree.get_blackboard()        # 懒创建的黑板
tree.get_root_node()         # 根节点
tree.get_last_status()       # 最近一次的状态码
tree.find_running_node()     # 当前正在运行的最深节点，未运行返回 null
```

```gdscript
tree.tree_finished.connect(
	func(status: int) -> void:
		print("树跑完了：", status)
)
```

`tree_finished` 只在非 `RUNNING` 时发出，`RUNNING` 期间不会重复发。

### 5.4 状态码的边界

| 节点 | SUCCESS | FAILURE | RUNNING |
| --- | --- | --- | --- |
| `BTAction` | 做完了 | 做不了 | 还在做 |
| `BTCondition` | 条件成立 | 条件不成立 | 不会返回 |
| `BTSequence` | 所有子节点成功 | 任一子节点失败 | 某子节点还在跑 |
| `BTSelector` | 任一子节点成功 | 所有子节点失败 | 某子节点还在跑 |
| `BTParallel` | 按 `require_all` 判定 | 任一子节点失败 | 还有子节点在跑 |

条件节点不要返回 `RUNNING`。父节点会误以为它还在评估，整棵树停在那里。

### 5.5 组合节点与 reactive

组合语义靠两个开关拼出来，而不是每种语义一个类。

| 节点 | 默认 `_stop_status` | 默认 `_completed_status` | 语义 |
| --- | --- | --- | --- |
| `BTSequence` | `FAILURE` | `SUCCESS` | 全部成功才算成功 |
| `BTSelector` | `SUCCESS` | `FAILURE` | 有一个成功就算成功 |
| `BTParallel` | 见下文 | 见下文 | 同时驱动所有子节点 |

`@export var reactive: bool = false` 是最重要的开关。

`reactive = false`（默认，记忆式）：从头跑到尾，中途遇到 `RUNNING` 就记住位置，下次从该位置继续。

```
[检查有目标] → SUCCESS，游标移到下一个
[追击] → RUNNING，记住索引 1
下一帧：直接从索引 1 继续，不再检查"有没有目标"
```

适合一旦开始就要做完的流程：开门动画、连招。

`reactive = true`（响应式）：每次都从第 0 个子节点重新评估。

```
[检查有目标] → false，整条链立刻失败
下一帧：又从第 0 个开始
```

适合条件一变就要立刻反应的流程：追击中目标消失立刻放弃。

```gdscript
# 上层选择用响应式：每次都重新判断该巡逻还是追击
# 下层追击用响应式：目标一消失立刻退出追击
Root:   BTSelector  reactive = true
Chase:  BTSequence  reactive = true
```

被取代的分支会收到 `interrupt()`。上一帧运行索引 1，这一帧停在索引 0，索引 1 有机会清理自己的状态（停止动画、释放引用）。`get_running_index()` 返回当前记忆的索引。

`BTParallel` 的 `@export var require_all: bool = true`：

- `true`：所有子节点都成功才算成功；任一失败立刻失败。
- `false`：任一子节点成功即成功；全部在跑时返回 `RUNNING`。

同帧驱动所有子节点，任一失败时中断其他还在跑的分支。

### 5.6 装饰节点

| 节点 | 属性 | 语义 |
| --- | --- | --- |
| `BTInverter` | — | `SUCCESS` ↔ `FAILURE`，`RUNNING` 透传 |
| `BTFailer` | — | 非 `RUNNING` 一律转成 `FAILURE` |
| `BTRepeater` | `repeat_times: int = 0` | 连续执行子节点 N 次，期间返回 `RUNNING`，`0` 表示无限 |
| `BTRetry` | `max_attempts: int = 3` | 失败后重置子节点重试，期间返回 `RUNNING`，`0` 表示不限 |
| `BTCooldown` | `cooldown_seconds: float = 1.0` | 子节点成功后进入冷却，冷却期内直接 `FAILURE` 且不执行子节点 |
| `BTRepeatUntil` | `expression`、`until_true: bool = true`、`max_repeats: int = 0` | 反复执行子节点直到表达式成立（或 `until_true = false` 时直到不成立），`max_repeats = 0` 表示不限次数 |
| `BTWhile` | `expression` | 表达式成立时每帧驱动子节点，不成立直接失败 |
| `BTTimeout` | `timeout_seconds: float = 1.0`、`succeed_on_timeout: bool` | 超过时限中断子节点，按 `succeed_on_timeout` 返回成功或失败 |
| `BTDoOnce` | — | 成功一次后锁死返回成功，直到 `restart()` |

细节：

- `BTRepeater` 的子节点失败时计数清零并立刻失败，不会重试。
- `BTRetry` 用尽次数后返回 `FAILURE`，不会无限循环。
- `BTCooldown` 只在子节点返回 `SUCCESS` 时开始冷却，`FAILURE` 不冷却。
- `BTRepeatUntil` 的表达式为空且 `max_repeats = 0` 时会一直重复，编辑器给出警告。
- `BTWhile` 的表达式为空时一次也不执行子节点，同样有警告。
- `BTTimeout` 的 `timeout_seconds` 必须大于 0。
- 所有装饰节点只允许一个子节点，多余或缺失会在 `_get_configuration_warnings()` 里提示。

### 5.7 效用选择

多个候选分支按分数竞争，选最高的执行，其余被中断：

```text
BTUtilitySelector        score_interval / min_score / hysteresis / min_dwell
└─ BTUtility             expression / weight
   └─ 具体行为
```

| 属性 | 默认 | 说明 |
| --- | --- | --- |
| `score_interval` | `0.15` | 每 0.15 秒重新打分，`0` 表示每帧都打分 |
| `min_score` | `0.05` | 低于这个分数不参与竞争；全部低于时选择器返回 `FAILURE` |
| `hysteresis` | `0.1` | 新候选要高出当前分 0.1 才切换，避免抖动 |
| `min_dwell` | `0.0` | 选中后至少保持多少秒才允许换 |

打分有两种写法：在 `BTUtility` 里填 `expression`（结果乘以 `weight`），或继承 `BTUtility` 覆写 `evaluate_score() -> float`。没有 `BTUtility` 包装的子节点按 0 分计，不参与竞争。

切换时旧分支被 `interrupt()`，收尾逻辑写在动作的 `interrupt()` 里。`get_chosen_index()` 与 `get_scores()` 返回当前选择与各路分数，调试时用。

### 5.8 条件中止

节点被 tick 前先检查观察条件，条件变了就打断自己或低优先级的兄弟：

```text
abort_mode = NONE / SELF / LOWER_PRIORITY / BOTH
observer   = 指定一个 BTCondition，留空时自动取子树里第一个条件
```

- `NONE`（默认）：不检查。
- `SELF`：观察条件失效时中断自己并返回 `FAILURE`。
- `LOWER_PRIORITY`：前序兄弟的观察条件成立时，中断后面正在运行的分支，组合节点从头重来。
- `BOTH`：两者都开。

条件节点自身不参与 `SELF` 判定。`find_observer()` 返回实际使用的条件节点，`observer_passes()` 返回本次检查结果。

### 5.9 叶子节点

动作 `BTAction` 是抽象类：

```gdscript
@abstract
class_name BTAction
extends BTNode

func tick(delta: float) -> BTNode.Status:
	return BTNode.Status.RUNNING   # 默认一直运行
```

继承它并覆写 `tick()`。

条件 `BTCondition` 有两种写法，可以混用。

写法一：在检查器里填 `expression`，不用写脚本。

```text
blackboard.get_value("hp", 0) > 0
```

```gdscript
blackboard.get_value("has_target", false)
actor.velocity.length() > 300.0
blackboard.get_value("hp", 0) > 0 and blackboard.get_value("mp", 0) > 10
```

可用变量只有 `actor` 与 `blackboard`。表达式在首次使用时编译并缓存，源字符串变了才重新编译。这是 Godot 的 `Expression`，只能写单个表达式：不能写 `if`、不能声明变量、不能调用不存在的属性。语法错误由 `_get_configuration_warnings()` 报出。

写法二：覆写 `check()`。

```gdscript
extends BTCondition


## 血量低于三成且没有在冷却时满足条件。
func check() -> bool:
	var board := get_blackboard()
	return board.get_value("hp", 0) < 30 and not board.get_value("healing", false)
```

`check()` 默认返回 `true`。有 `expression` 时优先用表达式，否则调 `check()`，所以带表达式的条件节点不需要覆写。条件节点返回 `SUCCESS` / `FAILURE`。

### 5.10 生命周期钩子

| 钩子 | 时机 | 用途 |
| --- | --- | --- |
| `before_run()` | 每次 tick 前 | 准备数据、更新黑板 |
| `after_run()` | 每次 tick 后 | 清理临时状态、上报 |
| `interrupt()` | 所在分支被取代或树被中断 | 停止动画、释放目标，必须幂等 |
| `restart()` | 树被重置 | 清空内部计数，回到初始状态 |

`interrupt()` 与 `restart()` 从根往下传播。组合节点只中断当前还在运行的那个子节点，不打扰其他分支。

- `interrupt()` 之后节点应当可以立刻再次 `tick()`，不要依赖先 `restart()`。
- 计数类装饰器必须覆写 `restart()` 把计数清零。

### 5.11 API

`BTNode`（抽象基类）

| 成员 | 类型 | 说明 |
| --- | --- | --- |
| `Status` | 枚举 | `SUCCESS` / `FAILURE` / `RUNNING`，全库唯一定义 |
| `AbortMode` | 枚举 | `NONE` / `SELF` / `LOWER_PRIORITY` / `BOTH` |
| `abort_mode` / `observer` | `@export` | 条件中止配置，见 5.8 |
| `tick(delta)` | `Status` | 唯一执行入口，默认 `FAILURE` |
| `before_run()` / `after_run()` | `void` | 每次 tick 前后的钩子 |
| `interrupt()` / `restart()` | `void` | 中断 / 重置 |
| `get_behavior_tree()` | `BehaviorTree` | 所属树 |
| `get_actor()` | `Node` | `tree.actor` |
| `get_blackboard()` | `Blackboard` | `tree.get_blackboard()` |
| `get_child_nodes()` | `Array[BTNode]` | 只包含 `BTNode` 类型的子节点 |
| `compile_expression(source)` / `evaluate_expression(compiled)` | `Expression` / `Variant` | 表达式工具，变量为 `actor`、`blackboard` |
| `_get_configuration_warnings()` | `PackedStringArray` | 结构检查，编辑器里显示黄色提示 |

`BTComposite` 额外提供 `reactive`、`get_running_index()`；`BTDecorator` 额外提供 `get_child_node()`；`BTUtilitySelector` 额外提供 `get_chosen_index()`、`get_scores()`。

## 6. 状态机与行为树结合

### 6.1 状态里跑行为树

```
Player (StateMachine)
├── Idle     (Node)
└── Combat   (Node, script=bt_state.gd, is_initial=false)
        └── Tree (Node, script=behavior_tree.gd, actor=../..)
            └── ... 一整棵行为树
```

`BTState` 是普通状态，只是它接管子行为树：

| 属性 | 说明 |
| --- | --- |
| `success_target` | 树返回 `SUCCESS` 时转移到的目标，留空则停留 |
| `failure_target` | 树返回 `FAILURE` 时转移到的目标，留空则停留 |
| `restart_on_enter` | 进入时是否重置树，默认 `true` |

- `enter()`：取第一个 `BehaviorTree` 子节点（没有就 `push_error`）；状态机有黑板时共用同一份；按 `restart_on_enter` 决定是否 `restart()`。
- `exit()`：`interrupt()` 树，避免残留的 `RUNNING` 节点继续推进。
- `tick()`：`tree.advance(delta)`；树跑完且目标非空时 `request_transition(target)`。

树察觉 `get_parent() is SMState` 后关掉自驱，同一帧不会被 tick 两次。

典型用法：战斗状态里挂一棵选择树，能攻击就攻击，否则走位，否则后撤。

### 6.2 行为树里跑状态机

```
Root (Sequence)
├── MoveToDoor (Action)
├── OpenDoor   (BTNode, script=bt_sub_state_machine.gd)
│       └── DoorMachine (StateMachine, auto_start=false)
│               ├── Closed (Node, is_initial=true)
│               └── Done   (Node)
└── WalkThrough (Action)
```

| 属性 | 说明 |
| --- | --- |
| `done_path` | 状态机进入该路径时返回 `SUCCESS` |
| `fail_path` | 状态机进入该路径时返回 `FAILURE` |

- 首次 `tick()` 时自动 `machine.start()`。
- 每次 `tick()` 调 `machine.advance(delta)`，把状态机当成「会返回状态码的叶子」。
- `interrupt()` 与 `restart()` 都调 `machine.stop()`，让子流程整体退出。

`done_path` 用绝对路径最稳妥，比如 `&"/DoorMachine/Done"`。

### 6.3 三种组合方式

| 方式 | 结构 | 适合 |
| --- | --- | --- |
| 状态机为主 | 状态机管模式，个别状态挂树 | 角色行为以模式划分为主 |
| 行为树为主 | 树管决策，个别分支挂状态机 | AI 决策为主，只有局部需要分步流程 |
| 并列共存 | 两套系统各自独立，只共享黑板 | 状态机管动画与移动，树管目标选择 |

选择时先确定「谁决定进入哪个模式」：

- 模式切换是角色的核心状态（死亡、受击、眩晕打断一切），用状态机做骨架。
- 模式内部的条件判断远比模式切换复杂，用行为树做骨架。
- 两者不要在同一层级争抢 tick。树挂在 `BTState` 下时不要再手动 `advance()`。

### 6.4 共享黑板

```gdscript
var board := Blackboard.new()
board.set_value("hp", 100)

machine.set_blackboard(board)      # 状态机递归下发
tree.get_blackboard()              # 树侧访问同一份
```

`BTState` 在 `enter()` 里把状态机的黑板交给树，两侧看到的是同一个对象，一侧写入另一侧立刻可见。

## 7. 在编辑器里使用

### 7.1 搭建状态机

1. 新建 `Node`，挂 `state_machine.gd`，或继承 `StateMachine` 的脚本。
2. 在它下面建子节点，每个挂继承 `SMState` 的状态脚本。
3. 给初始状态勾 `is_initial`。
4. 需要层级时在子节点位置再放一个 `StateMachine`。

### 7.2 搭建行为树

1. 新建 `Node`，挂 `behavior_tree.gd`。
2. 在检查器里把 `actor` 拖进来。
3. 在下面建唯一一个根节点（`BTSelector`、`BTSequence` 或任意 `BTNode`）。
4. 继续往下加组合、装饰、叶子。

配置检查集中在 `ArborMindStructure.check_*`：`BehaviorTree` 检查根节点数量，`BTComposite` / `BTParallel` 检查子节点数量，`BTDecorator` 要求恰好一个子节点，`BTCondition` 校验表达式。节点类的 `_get_configuration_warnings()` 直接调用这些函数，7.4 的结构视图用同一套规则，两边结论一致。配置不完整时问题列在结构视图底部，有问题的行左列显示黄色。

### 7.3 检查器默认值

| 节点 | 关键属性 | 建议值 |
| --- | --- | --- |
| `BehaviorTree` | `tick_rate` | 10（AI 决策） |
| `BehaviorTree` | `process_thread` | `PHYSICS`（与移动同步） |
| `BTSelector` | `reactive` | `true`（条件常变） |
| `BTSequence` | `reactive` | `false`（流程要稳定） |
| `BTRetry` | `max_attempts` | 3 |
| `BTCooldown` | `cooldown_seconds` | 按技能间隔 |
| `BTUtilitySelector` | `score_interval` | 0.15（每秒约 6 次重打分） |

### 7.4 结构视图

选中根状态机或行为树节点，检查器顶部会多出一块「结构」面板，两列展示整棵结构：左列是节点，右列是类型与状态标记。

| 标记 | 含义 |
| --- | --- |
| `根` | 这棵结构的最顶层 |
| `机` | 嵌套状态机，可以继续下钻 |
| `初始` | 勾了 `is_initial` |
| `激活` | 当前激活的直接子状态；只有运行时收集过子状态才可靠 |
| `运行中` / `成功` / `失败` | 行为树节点上次的返回码 |
| `表达式` / `覆写 check()` | 条件节点用的是哪种判定方式 |
| `成功→` / `失败→` | `BTState` 跑完后要转移到的目标 |
| `完成→` / `失败→` | `BTSubStateMachine` 的完成与失败路径 |
| `上次 …` / `已停用` | 行为树整体的上次状态与启用开关 |

左列每行前面是该节点类的图标，与场景树里一致；自定义脚本沿继承链回退到基类的图标。

左列显示黄色表示该节点有配置问题，面板底部逐条列出问题（清单见 7.5）。

- 点任意一行，场景树跳到对应节点。
- 视图只读节点属性与子节点，不调用实例方法，脚本不必写成 `@tool` 也能显示。
- 改了结构后点「刷新」重新读取，编辑器里不会自动跟随。
- 运行时的激活路径与黑板取值看第 8 章的面板。

结构视图的底层是纯函数 `ArborMindStructure.build_rows(node)`，返回每行的 `label` / `detail` / `depth` / `marks` / `path`，可以拿来做自己的工具窗口。

### 7.5 配置警告

这些检查同时驱动场景树里的黄色提示与结构视图底部的问题列表。

| 节点 | 触发条件 | 提示 |
| --- | --- | --- |
| `StateMachine` | 没有子状态 | 至少需要一个直接子状态 |
| `StateMachine` | 没有 `is_initial` | `start()` 无法启动 |
| `StateMachine` | 多个 `is_initial` | 只会使用第一个 |
| `StateMachine` | 子状态 `state_id` 重复 | 转移只会命中先找到的那个 |
| `StateMachine` | 嵌套机 `auto_start` 为开 | tick 由根机驱动，嵌套机不用自己启动 |
| `StateMachine` | 并行区域设了 `history_mode` | 并行机不记忆历史 |
| `SMState` | 守卫表达式解析失败 | 守卫表达式无法解析 |
| `BehaviorTree` | 根节点数量不是 1 | 需要一个根节点 / 多余节点被忽略 |
| `BTComposite` / `BTParallel` | 没有子节点 | 至少需要一个子节点 |
| `BTDecorator` | 子节点数不是 1 | 必须有且仅有一个子节点 |
| `BTCondition` | 表达式解析失败 | 条件表达式无法解析 |
| `BTRepeatUntil` | 表达式为空且 `max_repeats = 0` | 会无限重复 |
| `BTWhile` | 表达式为空 | 子节点不会执行 |
| `BTState` | 没有子 `BehaviorTree` / 两个目标都空 | 需要子行为树 / 跑完不会切换 |
| `BTSubStateMachine` | 没有子 `StateMachine` / 两个路径都空 | 需要子状态机 / 会一直返回运行中 |
| `Blackboard` | 键重复 / 默认值类型不符 | 键被重复声明 / 期望类型与实际不符 |

改完配置后黄色提示会自动消失：插件在相关属性（`state_id`、`is_initial`、`auto_start`、`expression`、目标路径等）变化、子节点增减或重命名时重算本级与上级的警告。

自定义节点脚本要自己加 `@tool`。`@tool` 不会被继承，只有带 `@tool` 的脚本才会被编辑器实例化并调用 `_get_configuration_warnings()`。不加也能正常运行，只是没有黄色提示，结构视图里该节点也不显示问题。

### 7.6 手写 .tscn

手工编辑 `.tscn` 而不是在编辑器里拖节点时，有两处会静默出错。

`Node` 类型的导出必须带 `node_paths` 元数据，只写路径在加载后是 `null`：

```ini
; 错误：actor 会是 null
[node name="Tree" type="Node" parent="."]
script = ExtResource("2_tree")
actor = NodePath("../Actor")
```

正确写法是在节点行加上 `node_paths`：

```ini
[node name="Tree" type="Node" parent="." node_paths=PackedStringArray("actor")]
script = ExtResource("2_tree")
actor = NodePath("../Actor")
tick_rate = 10.0
```

`node_paths` 里列出所有需要在场景内引用的 `Node` 导出属性名，`Blackboard` 这类 `Resource` 导出不需要。在编辑器里拖一次再保存，Godot 会自动补上这一行。

Godot 4.4+ 给每个脚本生成 `*.gd.uid`，仓库里已有的都在版本管理内。新增脚本时一起提交，否则换机器后引用可能失效。`.tscn` 里引用脚本用 `ExtResource`：

```ini
[ext_resource type="Script" path="res://demo/bt_demo/bt_demo.gd" id="1_demo"]
[ext_resource type="Script" path="res://addons/arbor_mind/nodes/behave_tree/behavior_tree.gd" id="2_tree"]
```

### 7.7 新建脚本模板

插件为六个带可覆写成员的基类各带一份空模板，放在 `addons/arbor_mind/script_templates/<基类>/`：

| 基类 | 模板文件 | 覆写的成员 |
| --- | --- | --- |
| `SMState` | `SMState/sm_state.gd` | `enter`、`exit`、`tick`、`handle_event` |
| `BTNode` | `BTNode/bt_node.gd` | `tick`、`before_run`、`after_run`、`interrupt`、`restart` |
| `BTAction` | `BTAction/bt_action.gd` | `tick` |
| `BTCondition` | `BTCondition/bt_condition.gd` | `check` |
| `BTDecorator` | `BTDecorator/bt_decorator.gd` | `tick` |
| `BTComposite` | `BTComposite/bt_composite.gd` | `_stop_status`、`_completed_status` |

启用插件时，这六份模板会被复制到项目根的 `res://script_templates/`。这是 Godot 新建脚本对话框默认读取的目录（项目设置 `editor/script/templates_search_path` 的默认值），按 `<模板目录>/<继承的类名>/<模板名>.gd` 的约定匹配。复制只补缺失文件：已经存在的同名文件不会被覆盖，想更新模板就先删掉旧副本再重新启用插件，或直接改 `res://script_templates/` 里的副本。`res://script_templates/` 是插件的生成物，建议列入 `.gitignore`（本仓库已忽略）。

用法：在脚本编辑器选 **文件 → 新建脚本…**（或在文件系统面板右键目录 → 新建 → 脚本），把「继承自」写成基类名（例如 `SMState`），再在「模板」下拉里选对应模板（例如 `sm_state`）。Godot 不会对模板内容做变量替换，生成的脚本以 `@tool` 开头并直接 `extends SMState`，每个可覆写成员都带文档注释与空实现；改成自己的类名、补上字段与逻辑即可。`@tool` 保留着，编辑器里才有配置警告和结构视图。

只需要为这六个基类建模板：`StateMachine`、`BehaviorTree` 与各个具体节点（`BTSequence`、`BTRepeat` 等）本身已经可以直接挂到场景里用。

## 8. 调试

### 8.1 打印状态变化

```gdscript
machine.state_changed.connect(
	func(from: SMState, to: SMState, reason: StringName) -> void:
		var from_path := from.get_state_path() if from != null else "<null>"
		print("[状态] %s → %s（%s）" % [from_path, to.get_state_path(), reason])
)
```

### 8.2 命令行自检

```bash
# 第一次跑之前先导入一次，否则全局类缓存里没有插件类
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

# 跑演示场景 400 帧
godot --headless --path . --fixed-fps 60 --quit-after 400 res://demo/hsm_demo.tscn
godot --headless --path . --fixed-fps 60 --quit-after 400 res://demo/bt_demo/bt_demo.tscn
```

`--quit-after` 要配 `--fixed-fps`：无头模式不限制帧率，delta 会小到接近 0，基于时间的状态切换永远等不到。

### 8.3 常见报错

| 报错 | 原因 | 处理 |
| --- | --- | --- |
| `Could not find base class "BTAction"` | `.godot` 全局类缓存没更新 | 先 `--editor --quit` 导入一次 |
| `The function signature doesn't match the parent` | 覆写时签名与基类不一致 | 对照基类，比如 `enter(from, payload)` |
| `Nonexistent function 'set_value' in base 'Nil'` | 黑板还没创建 | 用 `tree.get_blackboard()` |
| `Cannot call the parent class' virtual function` | 对原生虚函数用 `super.` | 从头构造返回值 |
| `转移失败 xxx：未找到同名状态` | 目标拼错或不在查找范围 | 接 `transition_rejected` 定位 |
| `单帧转移超过 N 次，丢弃剩余请求` | 转移形成环 | 调整 `max_transitions_per_frame` 或修逻辑 |

### 8.4 调试面板概览

插件在编辑器底部的调试器里注册一个 `ArborMind` 标签页。游戏运行起来后，可以对着运行中的实例看结构和值，不用加打印。

| 区域 | 内容 |
| --- | --- |
| 工具栏 | 实例下拉框、「立即刷新」 |
| 标签页 | 结构、节点图、问题、对比、时间线 |
| 结构页左侧 | 两列结构树：节点与状态 |
| 结构页右上 | 摊平后的黑板键值表 |
| 结构页右中 | 值输入与写入、转移目标与启停、行为树频率与中断重启 |
| 结构页右下 | 暂停与单步、表达式求值、监视表达式、断点 |
| 底部状态栏 | 连接状态、指令回执、错误原因 |

结构页的操作区在窄窗口里可以滚动，黑板表、监视表跟操作行都在同一列。

### 8.5 打开与连接

1. 编辑器打开项目，按 `F5` 运行场景，必须带调试器，不能用「运行时不带调试」。
2. 编辑器底部的调试器面板出现 `ArborMind` 标签页。
3. 顶部下拉框列出场景里所有根状态机与行为树，选中一个查看。

标签页在多次运行之间保留：游戏结束后状态栏显示「游戏进程已结束，等待下一次运行」，再次 `F5` 会自动接到新会话，上一次的数据被清空。

没连接时状态栏显示「等待游戏进程连接…」，此时点按钮提示「游戏进程未连接」。多开游戏进程时每个调试会话有独立标签页。

连接成功但 3 秒内没有数据，状态栏提示「调试会话已连接，但没收到数据」，依次确认：

1. 是否用 `F5` 带调试器运行。
2. 当前场景里有没有 `StateMachine` 或 `BehaviorTree`。中枢由它们自动挂载，一个都没有就没什么可上报。
3. 插件脚本是不是这次改过的版本，改过 `addons/arbor_mind/` 要重启编辑器。

### 8.6 结构视图

- 状态机按机 → 子机 → 叶子逐层展开，节点名就是场景里的节点名。
- 激活链上的状态标绿，右列标注「激活」，初始状态额外标注「初始」。
- 行为树按节点树展开，右列显示状态码，正在运行的节点标黄，默认展开到它。
- 点某个状态节点，它的 `get_state_path()` 会填进「目标」输入框，省得手敲。

结构树每 100 毫秒重建一次，重绘前记下折叠状态与选中行，重绘后还原，所以不会因为刷新而收起。

### 8.7 节点图

「节点图」页把同一棵树画成 `GraphEdit` 节点图：

- 每个节点一个框，标题是节点名，副标题是类型与状态（状态机标「激活 / 初始」，行为树标状态码）。
- 连线表示父子关系，从左往右分层，父节点在垂直方向居中于它的子树；连线是直角折线，先水平出、
  再竖直对齐、最后水平进，同一父节点的子节点共用一条竖线。
- 同一列的节点等宽左对齐，分叉呈矩形，不会出现斜向的尖叉。
- 绿色边框是激活链与执行成功的节点，黄色是正在运行的节点，红色是执行失败的节点，灰色是其余节点；
  连线颜色也从父节点过渡到子节点，分叉处一眼能看出上下两端的着色差异。
- 点节点会把它的路径填进结构页的「目标」，与点结构树等效。
- 「适配视图」缩放并滚动到能看见整棵树的位置。

树很大时用滚轮缩放、拖动空白处平移。快照每 100 毫秒刷新一次，但不会重置调好的视角；图是只读的，改值回结构页操作。只有新实例出现时才会自动重新适配视图。

### 8.8 问题列表

「问题」页是两列列表，集中展示两类问题：

- 配置警告：与场景树里的黄三角同源，都来自 `ArborMindStructure.check_node()`，例如「状态机至少需要一个直接子状态。」「行为树需要一个根节点。」
- 拒绝转移：运行时 `request_transition()` 没能执行时记下的记录，形如「拒绝转移：Nope：未找到同名状态」，守卫失败也在这里。

配置警告在游戏运行的每帧重算（随快照推送），改完场景结构刷新即可消失。拒绝记录只保留最近 50 条。第一列显示节点名，鼠标悬停看完整路径。

### 8.9 多实例对比

「对比」页把所有实例并成一张表：

| 列 | 含义 |
| --- | --- |
| 实例 | 节点名，悬停看完整路径 |
| 类型 | 状态机 / 行为树 |
| 状态 | 状态机显示激活路径，行为树显示最近一次根状态 |
| 黑板 | 该实例黑板上的键数量 |
| 问题 | 该实例子树下挂了几条配置问题 |

实例多时用它挑出有问题的那台，再去结构页或问题页细看。

### 8.10 时间线

「时间线」页按发生顺序记录事件，最新的在最下面：

- 转移：状态机每次跨状态切换记一条，形如 `/Player/Locomotion/Move → /Player/Combat/Attack（request）`。
- 行为树：行为树每次从运行中收尾记一条，标出成功或失败。

顶部过滤框按关键字筛 kind 与正文，输入 `Combat` 只看战斗相关，输入 `转移` 只看转移。

新记录追加到末尾，正在看的位置不会被 100 毫秒一次的刷新拉回顶部；只有缓存满 200 条丢掉最旧记录，或过滤词变化时才整体重建。

### 8.11 监视表达式

「监视」行把一条表达式挂到当前实例上，之后每次快照都重新求值，结果显示在下面的表里：

| 输入 | 结果示例 |
| --- | --- |
| `leaf.state_id` | `&"Idle"`（StringName） |
| `leaf.get_state_path()` | `"/Player/Locomotion/Idle"`（String） |
| `blackboard.get_value("player/hp")` | `100.0`（float） |
| `tree.get_last_status()` | `2`（int，2 表示运行中） |

点「监视」添加，点「清除」移除当前实例上的全部监视。语法错误的表达式在结果列标红并显示错误原因。

监视只从编辑器侧发起，注册表在运行中的游戏进程里，游戏重启后失效。

### 8.12 运行时改值

选中黑板表里的一行，键路径填进输入框，下方出现对应类型的编辑控件，改完点「写入」：

| 原值类型 | 编辑控件 |
| --- | --- |
| `int` | 数字框，步长 1 |
| `float` | 数字框，步长 0.1 |
| `bool` | 勾选框 |
| `String` | 文本输入框 |
| 其它（`Vector2`、`Resource` 等） | 文本输入框，走 `str_to_var()`，例如填 `Vector2(1, 2)` |

换键或换实例时控件按新值的类型重新切换。

- 写的是游戏进程里那份 `Blackboard`。它是从 `.tres` 加载、被多个实例共享时，改一个会改到全部（见 3.3）。
- 写入不触发任何信号，等待中的逻辑要等下一次 tick 才看到新值。
- 类型不符的写入在声明表模式下会被拒绝，状态栏显示失败原因。

### 8.13 发起转移

目标写法与代码里一致：

| 写法 | 含义 |
| --- | --- |
| `Move` | 从当前状态所属机器逐级向上找同名子状态 |
| `Locomotion/Move` | 相对于当前状态所在的机器 |
| `/Locomotion/Move` | 从根机的子级开始 |
| `/Player/Locomotion/Move` | 绝对路径，允许带根机名 |
| `^` | 交还父机，并切到父机的初始状态 |

面板的起点是选中的那台状态机，所以单名只在它是该机直接子状态时命中；跨层级时点左侧节点自动填绝对路径最稳。

指令到达游戏后立刻 `request_transition()` 加 `flush_transitions()`，点完即生效，不等下一帧。失败原因（找不到同名状态、路径中间不是状态机、守卫未通过）显示在状态栏，也进「问题」页。

### 8.14 暂停与单步

| 对象 | 暂停 | 单步 |
| --- | --- | --- |
| 行为树 | `set_debug_paused(true)`，`advance()` 直接返回 | `run_once(1 / tick_rate)` |
| 状态机 | `set_debug_paused(true)`，`advance()` 直接返回 | `advance(1 / 60)` |

- 单步绕开暂停：行为树走 `run_once()`，状态机临时解除暂停后调 `advance()`，再恢复暂停。
- 暂停只动 `_debug_paused`，不改 `enabled`；面板显示「暂停」的条件是 `is_debug_paused()` 或 `enabled == false`。
- 被 `BTState` 驱动的树同样受暂停影响，`BTState.tick` 调的也是 `advance()`。
- 手动调 `advance()` 的驱动方式也被暂停拦住，`advance()` 自身就会返回。
- 每次指令执行后立即补推一次快照，点「单步」时绿黄标记即时更新，不用等 100 毫秒轮询。

### 8.15 表达式求值

表达式框里写一行 GDScript，回车或点「求值」，结果显示为 `=> 值（类型）`。

| 变量 | 值 |
| --- | --- |
| `node` | 当前选中的实例（状态机或行为树） |
| `tree` | 行为树；在状态机上为 `null` |
| `machine` | 状态机；在行为树上为 `null` |
| `actor` | 行为树的 `actor`；在状态机上为 `null` |
| `blackboard` | 该实例的黑板，没有时按需创建 |
| `state` | 状态机的当前激活状态；在行为树上为 `null` |
| `leaf` | 状态机的当前激活叶子；在行为树上为 `null` |

```gdscript
blackboard.get_value("hp")
leaf.state_id
machine.get_active_path()
actor.position.x
tree.get_last_status()
machine.get_blackboard().has_value("target/position")
```

- 表达式在游戏进程里执行，能调任何公开方法。有副作用的方法要谨慎，比如直接调 `machine.advance()` 会打乱正常时序。
- 运行时错误（空引用、除零）只打到游戏控制台，面板仍显示 `=> null`，`Expression.execute()` 不抛异常。
- 语法错误在面板上直接报错，不执行。

### 8.16 断点

结构页的操作区里有「断点」行，支持两类：

| 类型 | 命中时机 | 匹配方式 |
| --- | --- | --- |
| 状态进入 | 状态机切到目标状态 | 完整路径，或 `*` 前缀 / `*` 后缀 |
| 节点 tick | 行为树节点被驱动 | 完整路径，或 `*` 前缀 / `*` 后缀 |

- 命中后只冻结状态机或行为树，游戏主循环照常跑，画面不卡。
- 冻结期间用「单步」推进一次，「继续」恢复。
- 状态断点在切换完成时直接上报（`report_state_enter`），不依赖信号连接，命中即冻结；节点断点在每次 tick 时判定。
- 加断点填目标路径，重复项会被忽略并提示「断点已存在」；「清空断点」删掉全部。断点列表在游戏进程里，每次增删都整体下发一次。
- 断点只在游戏进程的调试通道活跃时生效；没有断点时中枢不做任何额外判断。

### 8.17 时间线回放

时间线页底部有一条回放滑块。

- 中枢保留最近 64 帧的紧凑快照：激活路径、运行节点、根状态。
- 拖到某一帧，结构树与节点图按那一帧着色，状态栏显示「回放 i/n」，状态机各行的「激活」标记也按那一帧重算。
- 拖到最右端回到实时，继续游戏不会把滑块拽走。
- 回放只改显示，不会把游戏状态拨回去，也不会暂停游戏。要边看边停，先点「暂停」。

### 8.18 工作原理

| 脚本 | 位置 | 职责 |
| --- | --- | --- |
| `debug/arbor_mind_debug.gd`（`ArborMindDebug`） | 游戏进程 | 采集快照、执行指令、管理断点与监视 |
| `debug/arbor_mind_debugger_plugin.gd` | 编辑器 | 每个调试会话挂一个面板，转发消息 |
| `debug/arbor_mind_debug_panel.gd` | 编辑器 | 面板 UI 与交互 |
| `debug/arbor_mind_graph_view.gd` | 编辑器 | 节点图渲染 |

数据流：

1. 状态机与行为树在 `_ready()` 里调 `ArborMindDebug.ensure_runtime()`。编辑器进程直接返回，调试器没连接时也不会创建；中枢节点挂在场景树根上，与场景生命周期解耦。
2. 中枢以 10Hz 通过 `EngineDebugger` 推快照，每 100 毫秒一次，可以一次带上多帧。
3. 编辑器侧把快照渲染成结构树、黑板表与节点图。
4. 点按钮时面板把指令发回游戏，游戏执行后回执，并立即补推一次快照。

消息通道都带 `arbor_mind:` 前缀，不会和引擎自带通道冲突。快照带 `version = 1`，编辑器发现版本不一致会提示同步插件与游戏侧代码。

### 8.19 指令速查

| `op` | 参数 | 说明 |
| --- | --- | --- |
| `snapshot` | — | 立刻补推一次快照 |
| `set_value` | `board_id`、`path`、`value`、`type` | 写黑板，`type` 取 `int` / `float` / `bool` / `string` / `other` |
| `transition` | `machine_id`、`target` | 发起转移并立即 flush |
| `start_machine` / `stop_machine` | `machine_id` | 启停状态机 |
| `set_tick_rate` | `tree_id`、`value` | 改行为树频率 |
| `set_enabled` | `tree_id`、`value` | 开关行为树 |
| `interrupt` / `restart` | `tree_id` | 中断或重启行为树 |
| `set_paused` | `instance_id`、`paused` | 暂停 / 继续 |
| `step` | `instance_id` | 单步一次 |
| `eval` | `instance_id`、`code` | 执行表达式 |
| `watch` / `unwatch` | `instance_id`、`code` | 增删监视表达式，之后每次快照自动求值 |
| `set_breakpoints` | `items` | 整体替换断点列表，元素是 `{kind, target}`，`kind` 为 `state` 或 `node` |
| `clear_breakpoints` | — | 清空断点 |

回执统一是 `{ok, op, ...}`，失败时带 `error`，内容为中文原因。

### 8.20 限制

- 只在带调试器运行时可用。导出的正式包里 `EngineDebugger.is_active()` 为假，中枢不会创建，`ensure_runtime()` 也不会挂节点。
- 只上报根状态机与所有行为树。嵌套子机是父机的一部分，不单独出现在下拉框。
- 时间线保留最近 200 条事件，回放保留最近 64 帧，拒绝转移保留最近 50 条。监视结果只反映最近一次快照。
- 暂停与断点只冻结状态机与行为树，不冻结游戏主循环；物理体、动画、输入照常运行。
- 断点是事件断点（状态进入、节点 tick），不是源码行断点，看不到调用栈。
- 改了面板或通道脚本后需要重启编辑器才会用上新代码。

## 9. 性能与实践建议

状态机：

- 状态结构做成静态的。子状态只在 `_ready` 收集一次，运行时增删不会自动重新收集。
- 重逻辑放 `tick()`，不要放 `_process`。嵌套状态机的 `_process` 是被关掉的，写在里面不会跑。
- `is_in()` 是字符串前缀比较，每帧调几次没有问题；不要放在每帧上千次的循环里。
- 并行机的区域是依次 tick 的，区域数量直接影响每帧开销。

行为树：

- `tick_rate` 默认 10Hz 够用。需要动作细节的手感就放进叶子自己的 `_process`，而不是把整棵树提到 60Hz。
- `tick_rate = 0` 表示每帧都跑，只在调试或极短流程里用。
- 表达式条件只在源码变化时重新编译，但每次 tick 仍会执行一次。简单属性比较没问题，别在里面做重活。
- `reactive = true` 每次从头评估，`false` 记住游标。只在「条件一变就要立刻反应」的节点上开。
- 避免在 `tick()` 里创建对象或调 `get_nodes_in_group()`，这类开销移到 `enter()` / `before_run()`。
- `find_running_node()` 是调试接口，不要每帧调用。
- 效用选择按 `score_interval` 重打分，把间隔调小等于变相提高整棵子树的频率。

内存与生命周期：

- 状态与行为树节点都是 `Node`，跟着父节点释放，不需要手动清理。
- `Blackboard` 是 `Resource`，多处共享时注意 `duplicate(true)`。
- 调试中枢只在带调试器运行时创建，正式包里没有额外节点。

## 10. 常见问题与限制

**通配转移 `*` 没有实现。** 「从任何状态来」要匹配到哪一层、转移后怎么返回，语义都没定死。替代方案是绝对路径（`&"/Player/Combat/Attack"`）加 `&"^"`（交还父机）。

**转移等到帧末才执行。** 立刻切会让 `tick` 遍历激活链时数组变化，同帧多次请求的顺序也不可预测。帧末统一处理保证顺序稳定。

**`enter` / `exit` 不会因为切换层级被重复调用。** 切换走最近公共祖先，只有真正变化的段会 `exit` / `enter`，兄弟切换时父状态不受影响。

**`&"^"` 不是历史栈。** 它把控制权交还父机，父机切到自己的 `is_initial` 子状态。要回到之前那个兄弟状态，用 `history_mode`（见 4.15）或自己记路径。

**动作返回 `RUNNING` 会被父节点反复执行。** 只在父节点轮到它的时候。响应式组合每次从头评估，非响应式组合记住位置；`interrupt()` 之后不再被驱动。

**`reactive` 的开启时机。** 问一句「这个节点的条件变化时要不要立刻反应」，要就开。典型组合：选择节点开、追击序列开、开门动画关。

**条件节点返回 `RUNNING` 会让整棵树卡住。** 父节点会一直等它。条件只返回 `SUCCESS` / `FAILURE`。

**`BTState` 与 `BehaviorTree` 不会双重 tick。** 树检测到 `get_parent() is SMState` 会关掉自驱，只由状态的 `tick()` 推进。

**`BTSubStateMachine` 的子状态机不需要 `auto_start`。** 它在第一次 `tick()` 时自动 `start()`，作为嵌套状态机 `_process` 本来就是关的。

**转移请求没生效，也没有报错。** 依次检查：状态有没有所属机器（`get_machine() != null`）；请求是不是在 `advance()` 之前发的（只有 `advance` 会 flush）；单帧是不是超过了 `max_transitions_per_frame`（会有 warning）。

**在 `_process` 里调 `request_transition` 是可以的。** 会在下一次 `advance()` 的 flush 阶段执行。时序更清楚的写法是在状态的 `tick()` 或事件处理里请求。

**`Blackboard` 不加 `SM` 前缀。** 它同时被状态机与行为树使用，不属于任何一方。

**`get_path()` 与 `get_state_path()` 不是一回事。** 前者是 `Node` 的节点路径，后者是从根状态机算起的逻辑路径。

**插件不是必须启用的。** 状态机、行为树、黑板的运行时能力全由节点提供。调试面板与检查器结构视图通过 `EditorPlugin` 注册，需要启用插件。

| 现象 | 依次检查 |
| --- | --- |
| 调试器里没有 `ArborMind` 标签页 | 插件是否勾选；是否用 `F5` 带调试器运行；改过插件脚本后是否重启编辑器 |
| 标签页在，实例列表为空 | 是否带调试器运行；场景里有没有 `StateMachine` 或 `BehaviorTree`；状态栏是否显示「已连接但没收到数据」 |
| 面板改了黑板值，AI 没反应 | 状态是否只在 `enter()` 里读一次；值是否写进了共享资源（见 3.3）；写入不触发信号 |
| 检查器里填了黑板数据，运行时读不到 | 键是否为字符串；节点是否引用了同一个资源；代码里的 `set_blackboard()` 是否覆盖了检查器值 |

已知限制：

- 节点图与结构视图只在编辑器里，导出包内没有。
- 黑板在检查器里是原始字典编辑器，没有专门的键值表界面，嵌套层级要手动把值类型改成 `Dictionary`。
- 结构视图不自动刷新，改完结构手动点「刷新」；运行时的激活路径看第 8 章。
- 不支持 `*` 通配转移与状态栈。
- 运行时不支持动态增删状态，`_ready` 之后不再收集。
- `Blackboard` 没有变更通知，写入不触发信号，需要轮询或在 `tick` 里比较。
- 行为树没有黑板键名规范，键名靠团队约定，建议用 `hp`、`target/position` 这类分层路径。

## 11. API 速查

```gdscript
# ---------------- 状态机 ----------------
var machine := StateMachine.new()
machine.auto_start = false
machine.set_blackboard(board)
machine.add_child(state_node)
machine.start()
machine.stop()
machine.advance(delta)
machine.advance_physics(delta)
machine.is_in(&"/Locomotion")
machine.get_active_leaf().get_state_path()
machine.send_event(&"damaged", {"amount": 5})
machine.state_changed.connect(_on_changed)
machine.transition_rejected.connect(_on_rejected)

# 历史与并行
machine.history_mode = StateMachine.HistoryMode.DEEP
machine.clear_history()
machine.get_restore_chain()
machine.parallel = true
machine.get_active_states()      # 并行时全部区域
machine.get_active_path()        # "/Player/Combat/Attack|/Player/Defense/Guard"

# 调试暂停
machine.set_debug_paused(true)
machine.is_debug_paused()

# 状态里
request_transition(&"Run")
request_transition(&"^")
request_transition(&"/Player/Combat/Attack", {"why": "spotted"})

func enter(from: SMState, payload: Variant) -> void:
func exit(to: SMState, reason: StringName) -> void:
func tick(delta: float) -> void:
func physics_tick(delta: float) -> void:
func handle_event(event: StringName, payload: Variant) -> bool:
func can_enter(from: SMState, payload: Variant) -> bool:   # 转移守卫
@export var guard_expression: String = "blackboard.get_value(\"stamina\", 100) > 10"

# ---------------- 行为树 ----------------
var tree := BehaviorTree.new()
tree.actor = self
tree.tick_rate = 10.0
tree.process_thread = BehaviorTree.ProcessThread.PHYSICS
tree.advance(delta)
tree.run_once(delta)
tree.restart()
tree.interrupt()
tree.get_last_status()
tree.find_running_node()
tree.get_blackboard().set_value("hp", 10)
tree.tree_finished.connect(_on_finished)
tree.set_debug_paused(true)

# 叶子里
func tick(delta: float) -> BTNode.Status:
	return BTNode.Status.RUNNING
func check() -> bool:              # BTCondition
	return get_blackboard().get_value("hp", 0) > 0
func before_run() -> void:
func after_run() -> void:
func interrupt() -> void:
func restart() -> void:
get_actor()                        # 谁在执行
get_blackboard()                   # 共享数据

# 条件中止与效用
abort_mode = BTNode.AbortMode.LOWER_PRIORITY
observer = some_condition
BTUtilitySelector.score_interval = 0.15
BTUtilitySelector.min_score = 0.05
BTUtilitySelector.hysteresis = 0.1
BTUtilitySelector.min_dwell = 0.0
utility.expression = "blackboard.get_value(\"threat\", 0)"
utility.weight = 1.5

# ---------------- 组合 ----------------
# 状态里挂树
BTState             success_target / failure_target / restart_on_enter
# 树里挂状态机
BTSubStateMachine   done_path / fail_path
```
