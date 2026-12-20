class_name ArborMindDebug
extends Node


##
## 运行时调试中枢。
##
## 负责收集状态机与行为树的结构、激活路径与黑板内容，按固定频率推送给编辑器。[br]
## 中枢在游戏进程里常驻，未连接调试器（含正式包）时每帧只做一次连接判断，不采集任何数据。
##


## 调试消息前缀，游戏侧注册捕获与编辑器侧匹配都用它。[br]
## 编辑器侧据此捕获快照、指令与回执。
const CAPTURE_NAME: StringName = &"arbor_mind"

## 快照协议版本，编辑器与本值不一致时会提示重启游戏。[br]
## 面板与服务端必须一致。
const PROTOCOL_VERSION: int = 1

## 两次自动推送之间的间隔（秒）。
const SNAPSHOT_INTERVAL: float = 0.1

## 中枢节点名，用来避免重复创建。
const HUB_NAME: StringName = &"ArborMindDebugHub"

## 转移拒绝记录保留的条数，超出后丢弃最旧的。
const MAX_REJECTIONS: int = 50

## 时间线保留的事件条数，超出后从头部丢弃。
const MAX_EVENTS: int = 200

## 时间线回放保留的帧数，超出后从头部丢弃。
const MAX_FRAMES: int = 64


## 距下一次推送的累计时间。
var _accumulator: float = 0.0

## 最近捕获的转移拒绝记录。[br]
## 只保留最近 [constant MAX_REJECTIONS] 条，避免长时间运行后无限增长。
var _rejections: Array[Dictionary] = []

## 已经连过信号的实例 ID，避免重复连接。
var _watched: Array[int] = []

## 时间线：最近发生过的转移与行为树收尾。
var _events: Array[Dictionary] = []

## 每个实例上注册的监视表达式，键是实例 ID，值是表达式字符串数组。
var _watches: Dictionary[int, PackedStringArray] = {}

## 中枢是否已经请求过挂载，避免重复创建。[br]
## 挂载用 add_child.call_deferred，所以要单独记一个标记。
static var _spawned: bool = false

## 断点列表，元素为 [code]{kind, target}[/code]。[br]
## kind 取 "state"（状态进入）或 "node"（节点 tick）。
static var _breakpoints: Array[Dictionary] = []

## 中枢实例，静态的断点检查借它暂停目标实例。
static var _current: ArborMindDebug = null

## 最近一次命中的断点说明，随快照发给面板。
var _last_hit: String = ""

## 回放用的紧凑帧，环形保留最近 MAX_FRAMES 帧。
var _frames: Array[Dictionary] = []

## 是否已经播报过“调试通道已连接”。[br]
## 只播报一次，避免每帧刷屏。
var _announced: bool = false


## 确保调试中枢存在。[br]
## 调试器未连接或场景树未就绪时静默返回。
static func ensure_runtime() -> void:
	# 编辑器进程里不挂中枢，只有被调试的游戏进程才需要。
	if Engine.is_editor_hint():
		return
	# 不能在这里判断调试器是否就绪：游戏刚启动时调试通道可能还没连上，
	# 一旦在这里返回就再没有人重试，中枢永远不会创建。
	var loop := Engine.get_main_loop()
	if not loop is SceneTree:
		return
	var tree := loop as SceneTree
	if tree.root == null or _spawned or tree.root.has_node(NodePath(HUB_NAME)):
		return
	_spawned = true
	var hub := ArborMindDebug.new()
	hub.name = HUB_NAME
	# 挂在根节点上，与具体场景的生命周期解耦。
	# 这里通常发生在某个节点的 _ready 里，父节点正在布置子节点，必须延迟挂载。
	tree.root.add_child.call_deferred(hub)


func _ready() -> void:
	# 游戏暂停时也要继续上报，否则面板会停在暂停那一刻。
	process_mode = Node.PROCESS_MODE_ALWAYS
	_current = self
	EngineDebugger.register_message_capture(CAPTURE_NAME, _on_capture)
	print("[ArborMind] 调试中枢已启动，等待调试器连接")


func _process(delta: float) -> void:
	# 通道首次连通时播报一次，方便排查“面板收不到数据”。
	if not _announced and EngineDebugger.is_active():
		_announced = true
		print("[ArborMind] 调试通道已连接，开始推送快照")
	_accumulator += delta
	if _accumulator < SNAPSHOT_INTERVAL:
		return
	_accumulator = 0.0
	push_snapshot()


func _exit_tree() -> void:
	_current = null
	EngineDebugger.unregister_message_capture(CAPTURE_NAME)


## 是否配置了断点。[br]
## 节点 tick 时先问这里，没有断点就完全不额外开销。
static func is_breaking() -> bool:
	return not _breakpoints.is_empty()


## 设置断点列表。[br]
## 元素为 [code]{kind, target}[/code]，target 可以是完整路径或带 [code]*[/code] 的片段。
static func set_breakpoints(items: Array[Dictionary]) -> void:
	_breakpoints.clear()
	for item in items:
		var kind := String(item.get("kind", ""))
		var target := String(item.get("target", "")).strip_edges()
		if kind.is_empty() or target.is_empty():
			continue
		var entry: Dictionary[String, Variant] = {"kind": kind, "target": target}
		_breakpoints.append(entry)


## 清空全部断点，之后的 tick 不再命中。
static func clear_breakpoints() -> void:
	_breakpoints.clear()


## 状态进入时检查断点，命中则暂停所属状态机。
static func report_state_enter(state: SMState) -> void:
	if state == null or _breakpoints.is_empty():
		return
	var path := state.get_state_path()
	for entry in _breakpoints:
		if String(entry.get("kind", "")) != "state":
			continue
		if _matches(String(entry.get("target", "")), path):
			_hit(state, "状态进入 " + path)
			return


## 行为树节点 tick 时检查断点，命中则暂停所属行为树。
static func report_node_tick(node: BTNode) -> void:
	if node == null or _breakpoints.is_empty():
		return
	var path := _node_path(node)
	for entry in _breakpoints:
		if String(entry.get("kind", "")) != "node":
			continue
		if _matches(String(entry.get("target", "")), path):
			_hit(node, "节点 tick " + path)
			return


## 立即采集并推送一次快照。
func push_snapshot() -> void:
	if not EngineDebugger.is_active():
		return
	_sync_rejections()
	var snapshot := build_snapshot(get_tree().root)
	# 拒绝记录、时间线与监视结果只有运行中的中枢知道，单独并进快照。
	snapshot["rejections"] = _rejections.duplicate(true)
	snapshot["events"] = _events.duplicate(true)
	snapshot["watches"] = _evaluate_watches(get_tree().root)
	snapshot["breakpoints"] = _breakpoints.duplicate(true)
	snapshot["last_hit"] = _last_hit
	_record_frame(snapshot)
	snapshot["frames"] = _frames.duplicate(true)
	EngineDebugger.send_message(String(CAPTURE_NAME) + ":snapshot", [snapshot])


## 扫描场景树，给新出现的状态机接上拒绝转移的信号。[br]
## 场景是运行中动态加载的，因此每次推送前都补一遍。
func _sync_rejections() -> void:
	var root := get_tree().root
	if root != null:
		_watch_node(root)


## 递归给状态机接信号，已接过的按实例 ID 跳过。
func _watch_node(node: Node) -> void:
	if node is StateMachine:
		var machine := node as StateMachine
		var id := machine.get_instance_id()
		if not _watched.has(id):
			_watched.append(id)
			machine.transition_rejected.connect(_on_rejected)
			machine.state_changed.connect(_on_state_changed)
	elif node is BehaviorTree:
		var tree := node as BehaviorTree
		var id := tree.get_instance_id()
		if not _watched.has(id):
			_watched.append(id)
			tree.tree_finished.connect(_on_tree_finished)
	for child in node.get_children():
		_watch_node(child)


## 记下一次状态切换。
func _on_state_changed(from: SMState, to: SMState, reason: StringName) -> void:
	append_event(_events, {
		"time": Time.get_ticks_msec(),
		"kind": "转移",
		"text": "%s → %s（%s）" % [
			"无" if from == null else from.get_state_path(),
			"无" if to == null else to.get_state_path(),
			String(reason),
		],
	}, MAX_EVENTS)


## 记下一次行为树收尾。
func _on_tree_finished(status: int) -> void:
	append_event(_events, {
		"time": Time.get_ticks_msec(),
		"kind": "行为树",
		"text": "根状态：%s" % _status_text(status),
	}, MAX_EVENTS)


## 追加一条事件，超出上限时丢掉最旧的。
static func append_event(
	events: Array[Dictionary],
	event: Dictionary[String, Variant],
	limit: int
) -> void:
	events.append(event)
	while events.size() > limit:
		events.remove_at(0)


## 在一个实例上求值一条监视表达式。[br]
## 语法错误写进 [code]text[/code]，运行结果写进 [code]type[/code]。
static func evaluate_watch(node: Node, code: String) -> Dictionary[String, Variant]:
	var expression := Expression.new()
	if expression.parse(code, _eval_variables()) != OK:
		return {"ok": false, "code": code, "text": expression.get_error_text(), "type": ""}
	var result: Variant = expression.execute(_eval_inputs(node), null, false)
	return {
		"ok": true,
		"code": code,
		"text": var_to_str(result),
		"type": type_string(typeof(result)),
	}


## 求值所有已注册的监视表达式。
func _evaluate_watches(root: Node) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for instance_id in _watches:
		var node := _search_tree(root, int(instance_id))
		if node == null:
			continue
		for code in _watches[instance_id]:
			var row: Dictionary[String, Variant] = evaluate_watch(node, String(code))
			row["instance_id"] = int(instance_id)
			rows.append(row)
	return rows


## 监视与取消监视在运行中的中枢里处理，其余指令交给静态执行器。
func _run_command(command: Dictionary[String, Variant]) -> Dictionary[String, Variant]:
	var op := String(command.get("op", ""))
	if op == "watch":
		return _command_watch(command)
	if op == "unwatch":
		return _command_unwatch(command)
	return apply_command(get_tree().root, command)


## 把一个实例的监视表达式加入列表，重复的会被忽略。
func _command_watch(command: Dictionary[String, Variant]) -> Dictionary[String, Variant]:
	var instance_id := int(command.get("instance_id", 0))
	var code := String(command.get("code", ""))
	if code.is_empty():
		return {"ok": false, "error": "监视表达式不能为空"}
	if _search_tree(get_tree().root, instance_id) == null:
		return {"ok": false, "error": "找不到实例：%d" % instance_id}
	if not _watches.has(instance_id):
		_watches[instance_id] = PackedStringArray()
	var codes: PackedStringArray = _watches[instance_id]
	if not codes.has(code):
		codes.append(code)
		_watches[instance_id] = codes
	return {"ok": true}


## 从监视列表里移除一条表达式。
func _command_unwatch(command: Dictionary[String, Variant]) -> Dictionary[String, Variant]:
	var instance_id := int(command.get("instance_id", 0))
	var code := String(command.get("code", ""))
	if not _watches.has(instance_id):
		return {"ok": true}
	var codes: PackedStringArray = _watches[instance_id]
	codes.erase(code)
	if codes.is_empty():
		_watches.erase(instance_id)
	else:
		_watches[instance_id] = codes
	return {"ok": true}


## 行为树状态码到中文名称的映射。
static func _status_text(status: int) -> String:
	match status:
		0:
			return "成功"
		1:
			return "失败"
		2:
			return "运行中"
	return "未执行"


## 记下一条拒绝记录，超出上限时丢掉最旧的。
func _on_rejected(target: StringName, message: String) -> void:
	var entry: Dictionary[String, Variant] = {"target": String(target), "message": message}
	_rejections.append(entry)
	if _rejections.size() > MAX_REJECTIONS:
		_rejections.remove_at(0)


## 节点在场景树里的路径。[br]
## 尚未入树时退回节点名。
static func _node_path(node: Node) -> String:
	if node.is_inside_tree():
		return String(node.get_path())
	return String(node.name)


## 采集整棵场景树下的状态机与行为树，组装成一份快照。
static func build_snapshot(root: Node) -> Dictionary[String, Variant]:
	var instances: Array[Dictionary] = []
	if root != null:
		_collect_instances(root, instances)
	return {
		"version": PROTOCOL_VERSION,
		"instances": instances,
		"problems": _collect_problems(root),
	}


## 采集整棵场景树下的配置问题。[br]
## 与编辑器里的黄三角用同一套规则，运行期也能在面板里看到。
static func _collect_problems(root: Node) -> Array[Dictionary]:
	var problems: Array[Dictionary] = []
	if root == null:
		return problems
	_walk_problems(root, problems)
	return problems


## 递归收集单个节点的问题。
static func _walk_problems(node: Node, out: Array[Dictionary]) -> void:
	if node is SMState or node is BTNode:
		for message in ArborMindStructure.check_node(node):
			var problem: Dictionary[String, Variant] = {
				"path": _node_path(node),
				"message": String(message),
			}
			out.append(problem)
	for child in node.get_children():
		_walk_problems(child, out)


## 把黑板的嵌套字典摊平成 "player/hp" 这样的路径表，方便面板逐行展示。
static func flatten_board(board: Blackboard) -> Dictionary[String, Variant]:
	if board == null:
		return {}
	var result: Dictionary[String, Variant] = {}
	_flatten_values(board.board_content, "", result)
	return result


## 执行编辑器下发的指令并返回回执。[br]
## 失败时带上原因。
static func apply_command(
	root: Node,
	command: Dictionary[String, Variant]
) -> Dictionary[String, Variant]:
	var normalized: Dictionary[String, Variant] = typed(command)
	var op := String(normalized.get("op", ""))
	command = normalized
	match op:
		"set_value":
			return _command_set_value(root, command)
		"transition":
			return _command_transition(root, command)
		"start_machine", "stop_machine":
			return _command_machine_lifecycle(root, command, op)
		"set_tick_rate", "set_enabled", "interrupt", "restart":
			return _command_tree(root, command, op)
		"set_paused":
			return _command_set_paused(root, command)
		"step":
			return _command_step(root, command)
		"eval":
			return _command_eval(root, command)
		"set_breakpoints":
			var items: Array[Dictionary] = []
			items.assign(command.get("items", []))
			set_breakpoints(items)
			return {"ok": true}
		"clear_breakpoints":
			clear_breakpoints()
			return {"ok": true}
		# 面板的「立即刷新」只要一份新快照：回执发出后中枢会顺手再推一次。
		"snapshot":
			return {"ok": true}
	return {"ok": false, "error": "未知指令：%s" % op}


## 判断某条捕获名是否归本插件处理。[br]
## 引擎传进来的是冒号前的部分，例如 arbor_mind。
static func handles_capture(capture: String) -> bool:
	return capture == String(CAPTURE_NAME)


## 判断游戏侧收到的是不是指令消息。[br]
## 引擎回调已经去掉 capture 前缀，因此通常是 command。
static func is_command_message(message: String) -> bool:
	return message == "command" or message == String(CAPTURE_NAME) + ":command"


## 接收编辑器发来的指令，执行后回执并补推一次快照。
func _on_capture(message: String, data: Array[Variant]) -> bool:
	if not is_command_message(message):
		return false
	if data.is_empty() or not data[0] is Dictionary:
		return true
	var command: Dictionary[String, Variant] = typed(data[0])
	var ack := _run_command(command)
	# 回执带上指令名，面板据此决定显示在状态栏还是求值结果区。
	ack["op"] = String(command.get("op", ""))
	EngineDebugger.send_message(String(CAPTURE_NAME) + ":ack", [ack])
	# 指令往往改变了运行状态，立刻补推一次快照，面板不用等下一个周期。
	push_snapshot()
	return true


## 递归收集状态机与行为树，嵌套状态机只上报最外层。
static func _collect_instances(node: Node, out: Array[Dictionary]) -> void:
	for child in node.get_children():
		if child is StateMachine:
			# 嵌套状态机是父机的一个状态，只上报最外层，避免重复。
			if not child.get_parent() is StateMachine:
				out.append(_snapshot_machine(child as StateMachine))
		elif child is BehaviorTree:
			out.append(_snapshot_tree(child as BehaviorTree))
		_collect_instances(child, out)


## 把一台状态机打包成面板用的字典。
static func _snapshot_machine(machine: StateMachine) -> Dictionary[String, Variant]:
	var board := machine.get_blackboard()
	return {
		"id": machine.get_instance_id(),
		"kind": "machine",
		"name": String(machine.name),
		"path": machine.get_state_path(),
		"active_path": machine.get_active_path(),
		"paused": machine.is_debug_paused() or not machine.is_processing(),
		"tree": _machine_node(machine, machine.get_active_state()),
		"board_id": board.get_instance_id() if board != null else 0,
		"board": flatten_board(board),
	}


## 把状态机及其子状态树打包成节点字典。
static func _machine_node(machine: StateMachine, _active: SMState) -> Dictionary[String, Variant]:
	var children: Array[Dictionary] = []
	var actives := machine.get_active_states()
	for state in machine.get_child_states():
		children.append(_state_node(state, actives.has(state)))
	return {
		"id": machine.get_instance_id(),
		"label": String(machine.name),
		"type": _type_name(machine),
		"path": machine.get_state_path(),
		"state_id": String(machine.get_state_id()),
		"is_initial": machine.is_initial,
		"active": not actives.is_empty(),
		"children": children,
	}


## 把单个状态打包成节点字典，子机继续递归。
static func _state_node(state: SMState, active: bool) -> Dictionary[String, Variant]:
	var children: Array[Dictionary] = []
	if state is StateMachine:
		var machine := state as StateMachine
		var actives := machine.get_active_states()
		for child in machine.get_child_states():
			children.append(_state_node(child, actives.has(child)))
	return {
		"id": state.get_instance_id(),
		"label": String(state.name),
		"type": _type_name(state),
		"path": state.get_state_path(),
		"state_id": String(state.get_state_id()),
		"is_initial": state.is_initial,
		"active": active,
		"children": children,
	}


## 把一棵行为树打包成面板用的字典。
static func _snapshot_tree(tree: BehaviorTree) -> Dictionary[String, Variant]:
	var board := tree.get_blackboard()
	# 用脚本搭出来、还没进场景树的实例也能上报，这时退回节点名。
	var path := String(tree.name)
	if tree.is_inside_tree():
		path = String(tree.get_path())
	return {
		"id": tree.get_instance_id(),
		"kind": "tree",
		"name": String(tree.name),
		"path": path,
		"last_status": int(tree.get_last_status()),
		"enabled": tree.enabled,
		"paused": tree.is_debug_paused() or not tree.enabled,
		"tick_rate": tree.tick_rate,
		"tree": _bt_node(tree.get_root_node(), tree.find_running_node()),
		"board_id": board.get_instance_id() if board != null else 0,
		"board": flatten_board(board),
	}


## 把行为树节点打包成带状态码与运行标记的字典。
static func _bt_node(node: BTNode, running: BTNode) -> Dictionary[String, Variant]:
	if node == null:
		return {}
	var children: Array[Dictionary] = []
	for child in node.get_child_nodes():
		children.append(_bt_node(child, running))
	return {
		"id": node.get_instance_id(),
		"label": String(node.name),
		"type": _type_name(node),
		"path": _node_path(node),
		"status": node.get_debug_status(),
		"running": node == running,
		"children": children,
	}


## 取脚本的全局类名，取不到时退回原生类型名。
static func _type_name(node: Node) -> String:
	var script := node.get_script()
	if script is Script:
		var global_name := (script as Script).get_global_name()
		if global_name != &"":
			return String(global_name)
	return node.get_class()


## 把嵌套字典摊平成 [code]a/b[/code] 形式的键。
static func _flatten_values(
	source: Dictionary[String, Variant],
	prefix: String,
	out: Dictionary[String, Variant]
) -> void:
	for key in source:
		var path := String(key) if prefix.is_empty() else prefix + "/" + String(key)
		var value: Variant = source[key]
		if value is Dictionary:
			var nested: Dictionary[String, Variant] = typed(value)
			_flatten_values(nested, path, out)
		else:
			out[path] = value


## 按实例 ID 在场景树里查找节点。
static func _search_tree(node: Node, id: int) -> Node:
	for child in node.get_children():
		if child.get_instance_id() == id:
			return child
		var found := _search_tree(child, id)
		if found != null:
			return found
	return null


## 按黑板实例 ID 找回对应的黑板。
static func _find_blackboard(root: Node, id: int) -> Blackboard:
	if id == 0:
		return null
	var instances: Array[Dictionary] = []
	_collect_instances(root, instances)
	for instance in instances:
		if int(instance.get("board_id", 0)) != id:
			continue
		var owner := _search_tree(root, int(instance.get("id", 0)))
		if owner is StateMachine:
			return (owner as StateMachine).get_blackboard()
		if owner is BehaviorTree:
			return (owner as BehaviorTree).get_blackboard()
	return null


## 执行 [code]set_value[/code] 指令，返回是否写入成功。
static func _command_set_value(root: Node, command: Dictionary[String, Variant]
) -> Dictionary[String, Variant]:
	var board := _find_blackboard(root, int(command.get("board_id", 0)))
	if board == null:
		return {"ok": false, "error": "黑板不存在，可能已被释放"}
	var path := String(command.get("path", ""))
	if path.is_empty():
		return {"ok": false, "error": "黑板键不能为空"}
	var value: Variant = _convert_value(
		String(command.get("value", "")),
		String(command.get("type", "string"))
	)
	board.set_value(path, value)
	return {"ok": true, "value": value}


## 执行 [code]transition[/code] 指令，发起转移并立即结算队列。
static func _command_transition(root: Node, command: Dictionary[String, Variant]
) -> Dictionary[String, Variant]:
	var target := StringName(String(command.get("target", "")))
	if target == &"":
		return {"ok": false, "error": "转移目标不能为空"}
	var node := _search_tree(root, int(command.get("machine_id", 0)))
	if not node is StateMachine:
		return {"ok": false, "error": "状态机不存在，可能已被释放"}
	var machine := node as StateMachine
	machine.request_transition(target)
	# 立即结算，面板点一下就能看到结果，不必等下一帧。
	machine.flush_transitions()
	return {"ok": true}


## 执行 [code]start_machine[/code] 与 [code]stop_machine[/code] 指令。
static func _command_machine_lifecycle(root: Node, command: Dictionary[String, Variant], op: String
) -> Dictionary[String, Variant]:
	var node := _search_tree(root, int(command.get("machine_id", 0)))
	if not node is StateMachine:
		return {"ok": false, "error": "状态机不存在，可能已被释放"}
	var machine := node as StateMachine
	if op == "stop_machine":
		machine.stop()
	else:
		machine.start()
	return {"ok": true}


## 执行频率、启用、中断与重启这四类行为树指令。
static func _command_tree(root: Node, command: Dictionary[String, Variant], op: String
) -> Dictionary[String, Variant]:
	var node := _search_tree(root, int(command.get("tree_id", 0)))
	if not node is BehaviorTree:
		return {"ok": false, "error": "行为树不存在，可能已被释放"}
	var tree := node as BehaviorTree
	match op:
		"set_tick_rate":
			tree.tick_rate = float(command.get("value", tree.tick_rate))
		"set_enabled":
			tree.enabled = bool(command.get("value", tree.enabled))
		"interrupt":
			tree.interrupt()
		"restart":
			tree.restart()
	return {"ok": true}


## 执行 [code]set_paused[/code] 指令，只冻结状态机或行为树。
static func _command_set_paused(root: Node, command: Dictionary[String, Variant]
) -> Dictionary[String, Variant]:
	var node := _search_tree(root, int(command.get("instance_id", 0)))
	if node == null:
		return {"ok": false, "error": "目标实例不存在，可能已被释放"}
	var paused := bool(command.get("paused", true))
	if node is BehaviorTree:
		# 调试暂停只拦推进，不改 enabled，面板之外的行为保持一致。
		(node as BehaviorTree).set_debug_paused(paused)
		return {"ok": true, "paused": paused}
	if node is StateMachine:
		(node as StateMachine).set_debug_paused(paused)
		return {"ok": true, "paused": paused}
	return {"ok": false, "error": "只有状态机与行为树支持暂停"}


## 执行 [code]step[/code] 指令，绕过暂停推进一帧。
static func _command_step(root: Node, command: Dictionary[String, Variant]
) -> Dictionary[String, Variant]:
	var node := _search_tree(root, int(command.get("instance_id", 0)))
	if node == null:
		return {"ok": false, "error": "目标实例不存在，可能已被释放"}
	if node is BehaviorTree:
		var tree := node as BehaviorTree
		# 一次单步等于树上的一次 tick，用它的 tick 间隔作为时间片。
		var delta := 1.0 / tree.tick_rate if tree.tick_rate > 0.0 else 1.0 / 60.0
		tree.run_once(delta)
		return {"ok": true}
	if node is StateMachine:
		var machine := node as StateMachine
		# 单步要绕开暂停：先放行一次，再恢复原来的暂停状态。
		var was_paused := machine.is_debug_paused()
		machine.set_debug_paused(false)
		machine.advance(1.0 / 60.0)
		machine.set_debug_paused(was_paused)
		return {"ok": true}
	return {"ok": false, "error": "只有状态机与行为树支持单步"}


## 执行 [code]eval[/code] 指令，在实例上下文里求值表达式。
static func _command_eval(root: Node, command: Dictionary[String, Variant]
) -> Dictionary[String, Variant]:
	var node := _search_tree(root, int(command.get("instance_id", 0)))
	if node == null:
		return {"ok": false, "error": "目标实例不存在，可能已被释放"}
	var code := String(command.get("code", "")).strip_edges()
	if code.is_empty():
		return {"ok": false, "error": "表达式不能为空"}
	var expression := Expression.new()
	var error := expression.parse(code, _eval_variables())
	if error != OK:
		return {"ok": false, "error": "表达式语法错误：%s" % expression.get_error_text()}
	var value: Variant = expression.execute(_eval_inputs(node), null, true)
	return {
		"ok": true,
		"value": value,
		"text": var_to_str(value),
		"type": type_string(typeof(value)),
	}


## 求值表达式里可用的变量名。
static func _eval_variables() -> PackedStringArray:
	return PackedStringArray([
		"node",
		"tree",
		"machine",
		"actor",
		"blackboard",
		"state",
		"leaf",
	])


## 按变量名顺序准备求值所需的实参。
static func _eval_inputs(node: Node) -> Array[Variant]:
	var tree: BehaviorTree = node as BehaviorTree
	var machine: StateMachine = node as StateMachine
	var actor: Node = tree.actor if tree != null else null
	var blackboard: Blackboard = null
	if tree != null:
		blackboard = tree.get_blackboard()
	elif machine != null:
		blackboard = machine.get_blackboard()
	var state: SMState = machine.get_active_state() if machine != null else null
	var leaf: SMState = machine.get_active_leaf() if machine != null else null
	return [node, tree, machine, actor, blackboard, state, leaf]


## 把面板传来的文本按类型名转成 Variant。
static func _convert_value(text: String, type: String) -> Variant:
	match type:
		"int":
			return int(text)
		"float":
			return float(text)
		"bool":
			var lowered := text.strip_edges().to_lower()
			return lowered == "true" or lowered == "1"
		"other":
			return str_to_var(text)
	return text


## 断点命中：记录命中信息并冻结对应实例。
static func _hit(node: Node, description: String) -> void:
	# 暂停不依赖中枢：中枢可能还没挂上（例如自检环境），这里直接冻结。
	_pause_node(node)
	if _current == null or not is_instance_valid(_current):
		return
	_current._last_hit = description
	_current.push_snapshot()


## 冻结单个状态机或行为树，游戏主循环不受影响。
static func _pause_node(node: Node) -> void:
	# 只冻结状态机与行为树本身，游戏主循环照常运行。
	var cursor: Node = node
	while cursor != null:
		if cursor is StateMachine:
			(cursor as StateMachine).set_debug_paused(true)
			return
		if cursor is BehaviorTree:
			(cursor as BehaviorTree).set_debug_paused(true)
			return
		cursor = cursor.get_parent()


## 判断断点模式是否匹配某个路径，支持 [code]*[/code] 通配。
static func _matches(pattern: String, path: String) -> bool:
	if pattern.is_empty():
		return false
	if pattern == path:
		return true
	# 支持前后通配，例如 "*Attack" 匹配任意以 Attack 结尾的路径。
	if pattern.begins_with("*"):
		return path.ends_with(pattern.substr(1))
	if pattern.ends_with("*"):
		return path.begins_with(pattern.substr(0, pattern.length() - 1))
	return false


## 记录一帧紧凑快照，供时间线回放使用。
func _record_frame(snapshot: Dictionary[String, Variant]) -> void:
	# 只留回放要用的最小信息：激活路径、运行节点与根状态。
	var machines: Dictionary[String, String] = {}
	var trees: Dictionary[String, Variant] = {}
	for item in snapshot.get("instances", []):
		var instance: Dictionary[String, Variant] = typed(item)
		var key := str(instance.get("id", 0))
		if String(instance.get("kind", "")) == "machine":
			machines[key] = String(instance.get("active_path", ""))
			continue
		var tree_data: Dictionary[String, Variant] = typed(instance.get("tree", {}))
		var record: Dictionary[String, Variant] = {
			"status": int(instance.get("last_status", -1)),
			"running": _running_path(tree_data),
		}
		trees[key] = record
	var frame: Dictionary[String, Variant] = {
		"time": Time.get_ticks_msec(),
		"machines": machines,
		"trees": trees,
	}
	if _frames.size() >= MAX_FRAMES:
		_frames.remove_at(0)
	_frames.append(frame)


## 在一棵行为树里找当前运行节点的路径。
static func _running_path(node: Dictionary[String, Variant]) -> String:
	if node.is_empty():
		return ""
	if bool(node.get("running", false)):
		return String(node.get("path", ""))
	for child in node.get("children", []):
		var found := _running_path(child)
		if not found.is_empty():
			return found
	return ""


## 把经调试通道传来、丢掉元素类型的值深转换成带类型的容器。[br]
## 字典统一转成 [code]Dictionary[String, Variant][/code]，[br]
## 元素为字典的数组转成 [code]Array[Dictionary][/code]，其余数组原样返回。
static func typed(value: Variant) -> Variant:
	if value is Dictionary:
		var result: Dictionary[String, Variant] = {}
		for key in value:
			result[String(key)] = typed(value[key])
		return result
	if value is Array:
		var items: Array[Dictionary] = []
		if value.is_empty():
			return items
		if value[0] is Dictionary:
			for entry in value:
				var converted: Dictionary[String, Variant] = typed(entry)
				items.append(converted)
			return items
	return value
