class_name SMStateMachine
extends SMState


##
## 状态机：本身也是一个状态，因此可以在任意层级嵌套。
## 负责收集子状态、解析转移目标、按最近公共祖先切换，并向下驱动 tick。
##


## 直接子状态切换完成时发出；from 在首次进入时为 null。
signal state_changed(from: SMState, to: SMState, reason: StringName)

## 转移请求无法解析时发出，便于定位写错的路径。
signal transition_rejected(target: StringName, message: String)


## 是否在进入场景树时自动启动；只有根状态机需要为 true。
@export var auto_start: bool = true

## 单帧内允许执行的转移次数上限，用于防止 A→B→A 的死循环。
@export var max_transitions_per_frame: int = 8


## 子状态索引，键为 state_id 或节点名。
var _children_by_id: Dictionary[StringName, SMState] = {}

## 当前激活的直接子状态；未启动或已退出时为 null。
var _active: SMState = null

## 待执行的转移请求，元素为 {origin, target, payload}。
var _pending: Array[Dictionary] = []

## 本次 tick 内已执行的转移次数。
var _transitions_this_frame: int = 0


func _ready() -> void:
	_collect_children()
	if get_parent() is SMStateMachine:
		set_process(false)
		set_physics_process(false)
		return
	if auto_start:
		start()


func _process(delta: float) -> void:
	advance(delta)


func _physics_process(delta: float) -> void:
	advance_physics(delta)


## 覆写基类：把请求统一投递到根状态机的队列。
func request_transition(target: StringName, payload: Variant = null) -> void:
	var root := get_root_machine()
	root._pending.append({
		"origin": self,
		"target": target,
		"payload": payload,
	})


## 启动状态机，进入初始子状态。
func start() -> void:
	if _children_by_id.is_empty():
		_collect_children()
	if _active != null:
		push_warning("SMStateMachine: %s 已启动，忽略重复的 start()" % get_path())
		return
	var initial := get_initial_child()
	if initial == null:
		push_error("SMStateMachine: %s 没有可用的初始子状态" % get_path())
		return
	_switch_to(self, initial, &"start", null)


## 执行一次逻辑帧：链式 tick，随后执行排队中的转移。
func advance(delta: float) -> void:
	_transitions_this_frame = 0
	_tick_chain(delta, true)
	_flush_pending()


## 执行一次物理帧：链式 physics_tick，随后执行排队中的转移。
func advance_physics(delta: float) -> void:
	_transitions_this_frame = 0
	_tick_chain(delta, false)
	_flush_pending()


## 立即执行所有排队中的转移；正常流程由 advance 调用，一般无需手动触发。
func flush_transitions() -> void:
	_flush_pending()


## 返回当前激活的直接子状态。
func get_active_state() -> SMState:
	return _active


## 返回当前激活路径最末端的叶子状态；未启动时为 null。
func get_active_leaf() -> SMState:
	var cursor: SMState = _active
	while cursor != null and cursor is SMStateMachine:
		var next_state: SMState = (cursor as SMStateMachine)._active
		if next_state == null:
			break
		cursor = next_state
	return cursor


## 返回当前激活叶子的逻辑路径；未启动时返回空字符串。
func get_active_path() -> String:
	var leaf := get_active_leaf()
	if leaf == null:
		return ""
	return leaf.get_path()


## 按标识返回直接子状态，不存在时返回 null。
func get_child_state(id: StringName) -> SMState:
	var state: SMState = _children_by_id.get(id)
	return state


## 返回初始子状态：优先 is_initial，其次回退到第一个子状态。
func get_initial_child() -> SMState:
	var first: SMState = null
	for child in _children_by_id.values():
		var state := child as SMState
		if state == null:
			continue
		if state.is_initial:
			return state
		if first == null:
			first = state
	if first != null:
		push_warning("SMStateMachine: %s 没有 is_initial 的子状态，回退到第一个" % get_path())
	return first


## 是否已经收集到子状态。
func has_children() -> bool:
	return not _children_by_id.is_empty()


## 返回最顶层的状态机。
func get_root_machine() -> SMStateMachine:
	var cursor: SMStateMachine = self
	while cursor.get_machine() != null:
		cursor = cursor.get_machine()
	return cursor


## 判断当前激活叶子是否位于给定路径之下；路径可写相对或绝对形式。
func is_in(path: StringName) -> bool:
	var leaf := get_active_leaf()
	if leaf == null:
		return false
	var wanted := _absolute_path(String(path))
	var current := leaf.get_path()
	return current == wanted or current.begins_with(wanted + "/")


## 自下而上分发事件，任一状态消费即停止，并返回是否被消费。
func send_event(event: StringName, payload: Variant = null) -> bool:
	var chain := _active_chain(self)
	for index in range(chain.size() - 1, -1, -1):
		if chain[index].handle_event(event, payload):
			return true
	return false


## 下发黑板，并递归传递给所有子状态。
func set_blackboard(value: Blackboard) -> void:
	_blackboard = value
	for child in _children_by_id.values():
		var state := child as SMState
		if state == null:
			continue
		state._blackboard = value
		if state is SMStateMachine:
			(state as SMStateMachine).set_blackboard(value)


func _collect_children() -> void:
	_children_by_id.clear()
	for child in get_children():
		if not child is SMState:
			continue
		var state := child as SMState
		var id := state.get_state_id()
		if _children_by_id.has(id):
			push_error("SMStateMachine: %s 下存在重复的 state_id：%s" % [get_path(), id])
			continue
		state._machine = self
		state._blackboard = _blackboard
		_children_by_id[id] = state
		if state is SMStateMachine:
			(state as SMStateMachine)._collect_children()


func _tick_chain(delta: float, is_logic: bool) -> void:
	for state in _active_chain(self):
		if is_logic:
			state.tick(delta)
		else:
			state.physics_tick(delta)


func _active_chain(machine: SMStateMachine) -> Array[SMState]:
	var chain: Array[SMState] = [machine]
	var cursor: SMState = machine._active
	while cursor != null:
		chain.append(cursor)
		if cursor is SMStateMachine:
			cursor = (cursor as SMStateMachine)._active
		else:
			cursor = null
	return chain


func _enter_chain(host: SMStateMachine, node: SMState) -> Array[SMState]:
	var upward: Array[SMState] = []
	var cursor: SMState = node
	while cursor != null and cursor != host:
		upward.append(cursor)
		cursor = cursor.get_machine()
	if cursor != host:
		upward.clear()
	upward.reverse()
	var chain: Array[SMState] = upward
	var tail: SMState = node
	while tail is SMStateMachine:
		var machine := tail as SMStateMachine
		var inner := machine.get_initial_child()
		if inner == null:
			break
		chain.append(inner)
		tail = inner
	return chain


func _flush_pending() -> void:
	while not _pending.is_empty():
		if _transitions_this_frame >= max_transitions_per_frame:
			push_warning("SMStateMachine: 单帧转移超过 %d 次，丢弃剩余请求" % max_transitions_per_frame)
			_pending.clear()
			return
		var entry: Dictionary = _pending.pop_front()
		_transitions_this_frame += 1
		_execute(entry["origin"], entry["target"], entry["payload"])


func _execute(origin: SMStateMachine, target: StringName, payload: Variant) -> void:
	if target == &"^":
		_execute_up(origin, target, payload)
		return
	var text := String(target)
	var segments := text.split("/", false)
	if segments.is_empty():
		_reject(target, "路径为空")
		return
	if text.begins_with("/"):
		var absolute_node := _descend(self, segments)
		if absolute_node == null:
			_reject(target, "绝对路径无法解析")
			return
		_switch_to(self, absolute_node, target, payload)
		return
	if segments.size() > 1:
		var relative_node := _descend(origin, segments)
		if relative_node == null:
			_reject(target, "相对路径无法解析")
			return
		_switch_to(origin, relative_node, target, payload)
		return
	var machine: SMStateMachine = origin
	while machine != null:
		var child := machine.get_child_state(target)
		if child != null:
			_switch_to(machine, child, target, payload)
			return
		machine = machine.get_machine()
	_reject(target, "未找到同名状态")


func _execute_up(origin: SMStateMachine, target: StringName, payload: Variant) -> void:
	var parent := origin.get_machine()
	if parent == null:
		_reject(target, "根状态机没有上级可移交")
		return
	var initial := parent.get_initial_child()
	if initial == null:
		_reject(target, "上级状态机没有初始子状态")
		return
	_switch_to(parent, initial, target, payload)


func _descend(machine: SMStateMachine, segments: PackedStringArray) -> SMState:
	if segments.is_empty():
		return null
	var cursor := machine.get_child_state(StringName(segments[0]))
	for index in range(1, segments.size()):
		if cursor == null or not cursor is SMStateMachine:
			return null
		cursor = (cursor as SMStateMachine).get_child_state(StringName(segments[index]))
	return cursor


func _switch_to(host: SMStateMachine, node: SMState, reason: StringName, payload: Variant) -> void:
	var previous: SMState = host._active
	var old_chain := _active_chain(host)
	var old_branch: Array[SMState] = []
	for index in range(1, old_chain.size()):
		old_branch.append(old_chain[index])
	var new_branch := _enter_chain(host, node)
	var common := 0
	while common < old_branch.size() and common < new_branch.size():
		if old_branch[common] != new_branch[common]:
			break
		common += 1
	for index in range(old_branch.size() - 1, common - 1, -1):
		var leaving: SMState = old_branch[index]
		var to_state: SMState = null
		if index < new_branch.size():
			to_state = new_branch[index]
		leaving.exit(to_state, reason)
		if leaving is SMStateMachine:
			(leaving as SMStateMachine)._active = null
	host._active = new_branch[0]
	for index in range(common, new_branch.size() - 1):
		var holder: SMState = new_branch[index]
		if holder is SMStateMachine:
			(holder as SMStateMachine)._active = new_branch[index + 1]
	for index in range(common, new_branch.size()):
		var entering: SMState = new_branch[index]
		var enter_from: SMState = null
		if index < old_branch.size():
			enter_from = old_branch[index]
		entering.enter(enter_from, payload)
	state_changed.emit(previous, new_branch[0], reason)


func _reject(target: StringName, message: String) -> void:
	push_warning("SMStateMachine: 拒绝转移 %s：%s" % [target, message])
	transition_rejected.emit(target, message)


func _absolute_path(path: String) -> String:
	var root_path := get_root_machine().get_path()
	if path.begins_with("/"):
		if path == root_path or path.begins_with(root_path + "/"):
			return path
		return root_path + path
	return get_path() + "/" + path
