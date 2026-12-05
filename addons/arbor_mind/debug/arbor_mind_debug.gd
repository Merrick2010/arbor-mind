class_name ArborMindDebug
extends Node


##
## 运行时调试中枢。
##
## 负责在调试器连接后收集状态机与行为树的结构、激活路径与黑板内容，按固定频率推送给编辑器。[br]
## 未连接调试器（含正式包）时整个模块不会创建，游戏侧开销为零。
##


## 消息前缀。[br]
## 编辑器侧据此捕获快照、指令与回执。
const CAPTURE_NAME: StringName = &"arbor_mind"

## 快照协议版本。[br]
## 面板与服务端必须一致。
const PROTOCOL_VERSION: int = 1

## 两次自动推送之间的间隔（秒）。
const SNAPSHOT_INTERVAL: float = 0.1

## 中枢节点名，用来避免重复创建。
const HUB_NAME: StringName = &"ArborMindDebugHub"

## 转移拒绝记录的上限。
const MAX_REJECTIONS: int = 50


## 距下一次推送的累计时间。
var _accumulator: float = 0.0

## 最近捕获的转移拒绝记录。[br]
## 只保留最近 [constant MAX_REJECTIONS] 条，避免长时间运行后无限增长。
var _rejections: Array[Dictionary] = []

## 已经连过信号的状态机实例 ID，避免重复连接。
var _watched: Array[int] = []


## 确保调试中枢存在。[br]
## 调试器未连接或场景树未就绪时静默返回。
static func ensure_runtime() -> void:
	# 编辑器进程里不挂中枢，只有被调试的游戏进程才需要。
	if Engine.is_editor_hint():
		return
	if not EngineDebugger.is_active():
		return
	var loop := Engine.get_main_loop()
	if not loop is SceneTree:
		return
	var tree := loop as SceneTree
	if tree.root == null or tree.root.has_node(NodePath(HUB_NAME)):
		return
	var hub := ArborMindDebug.new()
	hub.name = HUB_NAME
	# 挂在根节点上，与具体场景的生命周期解耦。
	tree.root.add_child(hub)


func _ready() -> void:
	# 游戏暂停时也要继续上报，否则面板会停在暂停那一刻。
	process_mode = Node.PROCESS_MODE_ALWAYS
	EngineDebugger.register_message_capture(CAPTURE_NAME, _on_capture)


func _process(delta: float) -> void:
	_accumulator += delta
	if _accumulator < SNAPSHOT_INTERVAL:
		return
	_accumulator = 0.0
	push_snapshot()


func _exit_tree() -> void:
	EngineDebugger.unregister_message_capture(CAPTURE_NAME)


## 立即采集并推送一次快照。
func push_snapshot() -> void:
	if not EngineDebugger.is_active():
		return
	_sync_rejections()
	var snapshot := build_snapshot(get_tree().root)
	# 拒绝记录只有运行中的中枢知道，单独并进快照。
	snapshot["rejections"] = _rejections.duplicate(true)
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
	for child in node.get_children():
		_watch_node(child)


## 记下一条拒绝记录，超出上限时丢掉最旧的。
func _on_rejected(target: StringName, message: String) -> void:
	_rejections.append({"target": String(target), "message": message})
	if _rejections.size() > MAX_REJECTIONS:
		_rejections.remove_at(0)


## 节点在场景树里的路径；尚未入树时退回节点名。
static func _node_path(node: Node) -> String:
	if node.is_inside_tree():
		return String(node.get_path())
	return String(node.name)


## 采集整棵场景树下的状态机与行为树，组装成一份快照。
static func build_snapshot(root: Node) -> Dictionary:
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
			out.append({
				"path": _node_path(node),
				"message": String(message),
			})
	for child in node.get_children():
		_walk_problems(child, out)


## 把黑板的嵌套字典摊平成 "player/hp" 这样的路径表，方便面板逐行展示。
static func flatten_board(board: Blackboard) -> Dictionary:
	if board == null:
		return {}
	var result: Dictionary = {}
	_flatten_values(board.board_content, "", result)
	return result


## 执行编辑器下发的指令并返回回执。[br]
## 失败时带上原因。
static func apply_command(root: Node, command: Dictionary) -> Dictionary:
	var op := String(command.get("op", ""))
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
	return {"ok": false, "error": "未知指令：%s" % op}


func _on_capture(message: String, data: Array) -> bool:
	if message != String(CAPTURE_NAME) + ":command":
		return false
	if data.is_empty() or not data[0] is Dictionary:
		return true
	var command := data[0] as Dictionary
	var ack := apply_command(get_tree().root, command)
	# 回执带上指令名，面板据此决定显示在状态栏还是求值结果区。
	ack["op"] = String(command.get("op", ""))
	EngineDebugger.send_message(String(CAPTURE_NAME) + ":ack", [ack])
	# 指令往往改变了运行状态，立刻补推一次快照，面板不用等下一个周期。
	push_snapshot()
	return true


static func _collect_instances(node: Node, out: Array[Dictionary]) -> void:
	for child in node.get_children():
		if child is StateMachine:
			# 嵌套状态机是父机的一个状态，只上报最外层，避免重复。
			if not child.get_parent() is StateMachine:
				out.append(_snapshot_machine(child as StateMachine))
		elif child is BehaviorTree:
			out.append(_snapshot_tree(child as BehaviorTree))
		_collect_instances(child, out)


static func _snapshot_machine(machine: StateMachine) -> Dictionary:
	var board := machine.get_blackboard()
	return {
		"id": machine.get_instance_id(),
		"kind": "machine",
		"name": String(machine.name),
		"path": machine.get_state_path(),
		"active_path": machine.get_active_path(),
		"paused": not machine.is_processing(),
		"tree": _machine_node(machine, machine.get_active_state()),
		"board_id": board.get_instance_id() if board != null else 0,
		"board": flatten_board(board),
	}


static func _machine_node(machine: StateMachine, active: SMState) -> Dictionary:
	var children: Array[Dictionary] = []
	for state in machine.get_child_states():
		children.append(_state_node(state, state == active))
	return {
		"id": machine.get_instance_id(),
		"label": String(machine.name),
		"type": _type_name(machine),
		"path": machine.get_state_path(),
		"state_id": String(machine.get_state_id()),
		"is_initial": machine.is_initial,
		"active": active != null,
		"children": children,
	}


static func _state_node(state: SMState, active: bool) -> Dictionary:
	var children: Array[Dictionary] = []
	if state is StateMachine:
		var machine := state as StateMachine
		var child_active := machine.get_active_state()
		for child in machine.get_child_states():
			children.append(_state_node(child, child == child_active))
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


static func _snapshot_tree(tree: BehaviorTree) -> Dictionary:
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
		"paused": not tree.enabled,
		"tick_rate": tree.tick_rate,
		"tree": _bt_node(tree.get_root_node(), tree.find_running_node()),
		"board_id": board.get_instance_id() if board != null else 0,
		"board": flatten_board(board),
	}


static func _bt_node(node: BTNode, running: BTNode) -> Dictionary:
	if node == null:
		return {}
	var children: Array[Dictionary] = []
	for child in node.get_child_nodes():
		children.append(_bt_node(child, running))
	return {
		"id": node.get_instance_id(),
		"label": String(node.name),
		"type": _type_name(node),
		"status": node.get_debug_status(),
		"running": node == running,
		"children": children,
	}


static func _type_name(node: Node) -> String:
	var script := node.get_script()
	if script is Script:
		var global_name := (script as Script).get_global_name()
		if global_name != &"":
			return String(global_name)
	return node.get_class()


static func _flatten_values(source: Dictionary, prefix: String, out: Dictionary) -> void:
	for key in source:
		var path := String(key) if prefix.is_empty() else prefix + "/" + String(key)
		var value: Variant = source[key]
		if value is Dictionary:
			_flatten_values(value, path, out)
		else:
			out[path] = value


static func _search_tree(node: Node, id: int) -> Node:
	for child in node.get_children():
		if child.get_instance_id() == id:
			return child
		var found := _search_tree(child, id)
		if found != null:
			return found
	return null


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


static func _command_set_value(root: Node, command: Dictionary) -> Dictionary:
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


static func _command_transition(root: Node, command: Dictionary) -> Dictionary:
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


static func _command_machine_lifecycle(root: Node, command: Dictionary, op: String) -> Dictionary:
	var node := _search_tree(root, int(command.get("machine_id", 0)))
	if not node is StateMachine:
		return {"ok": false, "error": "状态机不存在，可能已被释放"}
	var machine := node as StateMachine
	if op == "stop_machine":
		machine.stop()
	else:
		machine.start()
	return {"ok": true}


static func _command_tree(root: Node, command: Dictionary, op: String) -> Dictionary:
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


static func _command_set_paused(root: Node, command: Dictionary) -> Dictionary:
	var node := _search_tree(root, int(command.get("instance_id", 0)))
	if node == null:
		return {"ok": false, "error": "目标实例不存在，可能已被释放"}
	var paused := bool(command.get("paused", true))
	if node is BehaviorTree:
		(node as BehaviorTree).enabled = not paused
		return {"ok": true, "paused": paused}
	if node is StateMachine:
		var machine := node as StateMachine
		machine.set_process(not paused)
		machine.set_physics_process(not paused)
		return {"ok": true, "paused": paused}
	return {"ok": false, "error": "只有状态机与行为树支持暂停"}


static func _command_step(root: Node, command: Dictionary) -> Dictionary:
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
		(node as StateMachine).advance(1.0 / 60.0)
		return {"ok": true}
	return {"ok": false, "error": "只有状态机与行为树支持单步"}


static func _command_eval(root: Node, command: Dictionary) -> Dictionary:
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


static func _eval_inputs(node: Node) -> Array:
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
