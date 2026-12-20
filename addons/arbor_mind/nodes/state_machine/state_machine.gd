@tool
@icon("uid://d1xnu4l7ukbfu")
class_name StateMachine
extends SMState


##
## 状态机。
##
## 本身也是一个状态，因此可以在任意层级嵌套。[br]
## 负责收集子状态、解析转移目标、按最近公共祖先切换，并向下驱动 [code]tick[/code]。
##


## 直接子状态切换完成时发出。[br]
## [param from] 在首次进入时为 null。
signal state_changed(from: SMState, to: SMState, reason: StringName)

## 转移请求无法解析时发出。[br]
## [param message] 说明原因，便于定位写错的路径。
signal transition_rejected(target: StringName, message: String)


## 历史状态模式。[br]
## 决定重新进入状态机时恢复到哪个子状态。
enum HistoryMode {
	NONE, ## 不记忆历史，进入时回到初始子状态。
	SHALLOW, ## 只记住最近一次激活的直接子状态。
	DEEP, ## 记住最近一次激活的整条链。
}


## 是否在进入场景树时自动启动。[br]
## 只有根状态机需要为 true。
@export var auto_start: bool = true:
	set(value):
		auto_start = value
		ArborMindStructure.refresh_warnings(self)

## 单帧内允许执行的转移次数上限，用于防止 [code]A→B→A[/code] 的死循环。
@export var max_transitions_per_frame: int = 8

## 共享黑板，可在检查器里直接编辑数据。[br]
## 通常只在根状态机上设置，子状态与子机自动继承。
@export var blackboard: Blackboard = null

## 历史状态模式，默认不记忆。[br]
## 记忆只在切换离开本机时生效，重新进入本机时恢复。
@export var history_mode: HistoryMode = HistoryMode.NONE

## 并行模式：所有直接子状态都是同时激活的区域。[br]
## 区域之间互不干扰，事件会广播给每个区域。[br]
## 并行机忽略 [member history_mode]。
@export var parallel: bool = false


## 子状态索引，键为 [code]state_id[/code] 或节点名。
var _children_by_id: Dictionary[StringName, SMState] = {}

## 当前激活的直接子状态。[br]
## 未启动或已退出时为 null。
var _active: SMState = null

## 待执行的转移请求，元素为 [code]{origin, target, payload}[/code]。
var _pending: Array[Dictionary] = []

## 本次 [code]tick[/code] 内已执行的转移次数。
var _transitions_this_frame: int = 0

## 调试器暂停标记，为 true 时 [code]advance[/code] 直接返回。
var _debug_paused: bool = false

## 并行模式下各区域当前激活的状态，键为区域标识。
var _regions: Dictionary[StringName, SMState] = {}

## 上次激活的直接子状态，供 SHALLOW / DEEP 恢复。
var _history: SMState = null

## 上次激活的整条链（不含本机），供 DEEP 恢复。
var _history_chain: Array[SMState] = []


func _ready() -> void:
	# 编辑器里只读结构即可，不启动状态机，避免编辑场景时跑逻辑。
	if Engine.is_editor_hint():
		set_process(false)
		set_physics_process(false)
		return
	# 调试器连接时才创建上报中枢，正式包里这一次调用会立刻返回。
	ArborMindDebug.ensure_runtime()
	# 检查器里指定的黑板先落地，随后收集子状态时才能一并下发；代码里已指定时以代码为准。
	if _blackboard == null and blackboard != null:
		set_blackboard(blackboard)
	_collect_children()
	# 嵌套状态机只负责收集子状态，tick 统一由根机向下驱动。
	if get_parent() is StateMachine:
		set_process(false)
		set_physics_process(false)
		return
	if auto_start:
		start()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	advance(delta)


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	advance_physics(delta)


## 检查结构与配置问题，供编辑器在场景树里提示。
func _get_configuration_warnings() -> PackedStringArray:
	# 规则集中在结构检查里，编辑器里的占位实例也能按属性算出来。
	return ArborMindStructure.check_state_machine(self)


## 覆写基类：把请求统一投递到根状态机的队列。
func request_transition(target: StringName, payload: Variant = null) -> void:
	# 请求只入队，真正的切换由驱动方在本帧末尾统一执行。
	var root := get_root_machine()
	var entry: Dictionary[String, Variant] = {
		"origin": self,
		"target": target,
		"payload": payload,
	}
	root._pending.append(entry)


## 启动状态机，进入初始子状态。
func start() -> void:
	# 纯代码搭树时 _ready 可能尚未触发，这里按需收集一次。
	if _blackboard == null and blackboard != null:
		set_blackboard(blackboard)
	if _children_by_id.is_empty():
		_collect_children()
	if parallel:
		if not _regions.is_empty():
			push_warning("StateMachine: %s 已启动，忽略重复的 start()" % get_state_path())
			return
		_start_parallel()
		return
	if _active != null:
		push_warning("StateMachine: %s 已启动，忽略重复的 start()" % get_state_path())
		return
	var initial := get_initial_child()
	if initial == null:
		push_error("StateMachine: %s 没有可用的初始子状态" % get_state_path())
		return
	_switch_to(self, initial, &"start", null)


## 立即退出当前激活链，回到未启动状态。[br]
## 之后可以再次 start。
func stop() -> void:
	if parallel:
		if _regions.is_empty():
			return
		_stop_parallel()
		return
	if _active == null:
		return
	var chain := _active_chain(self)
	# 从最深的状态开始退出，保证子状态先于父状态收尾。
	for index in range(chain.size() - 1, 0, -1):
		var state := chain[index]
		state.exit(null, &"stop")
		if state is StateMachine:
			(state as StateMachine)._active = null
	_active = null
	_pending.clear()


## 执行一次逻辑帧：链式 [code]tick[/code]，随后执行排队中的转移。
func advance(delta: float) -> void:
	if _debug_paused:
		return
	_transitions_this_frame = 0
	# 先 tick 再执行转移，本次 tick 看到的仍是转移前的状态。
	_tick_chain(delta, true)
	_flush_pending()


## 执行一次物理帧：链式 physics_tick，随后执行排队中的转移。
func advance_physics(delta: float) -> void:
	if _debug_paused:
		return
	_transitions_this_frame = 0
	_tick_chain(delta, false)
	_flush_pending()


## 立即执行所有排队中的转移。[br]
## 正常流程由 advance 调用，一般无需手动触发。
func flush_transitions() -> void:
	_flush_pending()


## 返回当前激活的直接子状态。[br]
## 并行机返回第一个区域，完整列表请用 get_active_states。
func get_active_state() -> SMState:
	if parallel:
		var regions := get_active_states()
		if regions.is_empty():
			return null
		return regions[0]
	return _active


## 返回所有激活的直接子状态。[br]
## 单链状态机最多一个元素，并行机按子节点顺序返回每个区域。
func get_active_states() -> Array[SMState]:
	var states: Array[SMState] = []
	if not parallel:
		if _active != null:
			states.append(_active)
		return states
	for region in _region_roots():
		states.append(region)
	return states


## 返回当前激活路径最末端的叶子状态。[br]
## 未启动时为 null。[br]
## 并行机返回第一个区域的叶子。
func get_active_leaf() -> SMState:
	var root := get_active_state()
	if root == null:
		return null
	return _leaf_of(root)


## 返回当前激活叶子的逻辑路径。[br]
## 未启动时返回空字符串。[br]
## 并行机用 [code]|[/code] 连接各区域的叶子路径。
func get_active_path() -> String:
	if parallel:
		var parts := PackedStringArray()
		for region in _region_roots():
			var leaf := _leaf_of(region)
			if leaf != null:
				parts.append(leaf.get_state_path())
		return "|".join(parts)
	var leaf := get_active_leaf()
	if leaf == null:
		return ""
	return leaf.get_state_path()


## 按标识返回直接子状态，不存在时返回 null。
func get_child_state(id: StringName) -> SMState:
	var state: SMState = _children_by_id.get(id)
	return state


## 返回所有直接子状态。[br]
## 顺序取决于字典遍历，调试与遍历场景使用。
func get_child_states() -> Array[SMState]:
	var states: Array[SMState] = []
	for state in _children_by_id.values():
		states.append(state)
	return states


## 返回初始子状态：优先 [code]is_initial[/code]，其次回退到第一个子状态。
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
		push_warning("StateMachine: %s 没有 is_initial 的子状态，回退到第一个" % get_state_path())
	return first


## 进入本机时应该恢复的子状态。[br]
## 有历史且历史仍然有效时用历史，否则回退到 is_initial。
func get_restore_child() -> SMState:
	if history_mode != HistoryMode.NONE and _is_history_valid(_history):
		return _history
	return get_initial_child()


## 进入本机时应该恢复的整条链（不含本机）。[br]
## 只有 DEEP 模式、且链上每个节点都还有效时返回非空。
func get_restore_chain() -> Array[SMState]:
	var chain: Array[SMState] = []
	if history_mode != HistoryMode.DEEP:
		return chain
	for state in _history_chain:
		if not _is_history_valid(state):
			return chain
		chain.append(state)
	return chain


## 清空本机记住的历史状态。
func clear_history() -> void:
	_history = null
	_history_chain.clear()


## 设置调试暂停。[br]
## 暂停只拦住 [code]advance[/code] / [code]advance_physics[/code]，不影响游戏主循环。
func set_debug_paused(value: bool) -> void:
	_debug_paused = value


## 是否处于调试断点造成的暂停。
func is_debug_paused() -> bool:
	return _debug_paused


## 是否已经收集到子状态。
func has_children() -> bool:
	return not _children_by_id.is_empty()


## 返回最顶层的状态机，嵌套时沿父级向上找。
func get_root_machine() -> StateMachine:
	var cursor: StateMachine = self
	while cursor.get_machine() != null:
		cursor = cursor.get_machine()
	return cursor


## 判断当前激活叶子是否位于给定路径之下。[br]
## 路径可写相对或绝对形式。
func is_in(path: StringName) -> bool:
	# 前缀匹配：&/Locomotion 也能命中 /Player/Locomotion/Idle。
	var wanted := _absolute_path(String(path))
	for state in _active_chain(self):
		var current := state.get_state_path()
		if current == wanted or current.begins_with(wanted + "/"):
			return true
	return false


## 自下而上分发事件，任一状态消费即停止。[br]
## 被某个状态消费时返回 [code]true[/code]，没有状态消费时返回 [code]false[/code]。
func send_event(event: StringName, payload: Variant = null) -> bool:
	# 从叶子往根冒泡，第一个消费事件的状态终止传播。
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
		if state is StateMachine:
			(state as StateMachine).set_blackboard(value)


## 递归收集直接子状态，登记标识、所属机器与黑板。
func _collect_children() -> void:
	# 递归收集，让每个子状态都能拿到所属机器与黑板。
	_children_by_id.clear()
	for child in get_children():
		if not child is SMState:
			continue
		var state := child as SMState
		var id := state.get_state_id()
		if _children_by_id.has(id):
			push_error("StateMachine: %s 下存在重复的 state_id：%s" % [get_state_path(), id])
			continue
		state._machine = self
		state._blackboard = _blackboard
		_children_by_id[id] = state
		if state is StateMachine:
			(state as StateMachine)._collect_children()


## 按激活链顺序 tick，父状态先于子状态。
## [param is_logic] 为 true 时走 [method SMState.tick]，否则走 [method SMState.physics_tick]。
func _tick_chain(delta: float, is_logic: bool) -> void:
	# 父状态先 tick，便于在子状态之前做导航、转向这类整机级处理。
	for state in _active_chain(self):
		if is_logic:
			state.tick(delta)
		else:
			state.physics_tick(delta)


## 返回从驱动方到叶子的完整激活链。
func _active_chain(machine: StateMachine) -> Array[SMState]:
	# 返回 [驱动方, 直接子状态, ... , 叶子] 的完整激活链。
	var chain: Array[SMState] = [machine]
	for state in _chain_from_active(machine):
		chain.append(state)
	return chain


## 取激活链里不含机器自身的部分。
## 并行机把各区域的链首尾相接。
func _chain_from_active(machine: StateMachine) -> Array[SMState]:
	# 并行机把每个区域的链首尾相接，单链机就是一路向下的那条链。
	var states: Array[SMState] = []
	if machine.parallel:
		for region in machine._region_roots():
			states.append_array(machine._chain_from(region))
		return states
	var cursor: SMState = machine._active
	while cursor != null:
		states.append(cursor)
		if cursor is StateMachine:
			cursor = (cursor as StateMachine)._active
		else:
			cursor = null
	return states


## 算出进入 [param node] 时要依次 enter 的状态链。
## 尾部按历史或初始子状态一路补到叶子。
func _enter_chain(host: StateMachine, node: SMState) -> Array[SMState]:
	# 先沿 _machine 向上收齐到 host 的直接子状态，再向下补到初始叶子。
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
	while tail is StateMachine:
		var machine := tail as StateMachine
		# DEEP 模式优先整条恢复，恢复不了再逐级取历史或初始子状态。
		var restored := machine.get_restore_chain()
		if not restored.is_empty():
			for state in restored:
				chain.append(state)
			break
		var inner := machine.get_restore_child()
		if inner == null:
			break
		chain.append(inner)
		tail = inner
	return chain


## 执行本帧排队的转移请求。
## 超过 [member max_transitions_per_frame] 时丢弃剩余请求并警告。
func _flush_pending() -> void:
	# 同帧内 tick 新产生的请求也在这里执行，直到队列为空或达到上限。
	while not _pending.is_empty():
		if _transitions_this_frame >= max_transitions_per_frame:
			push_warning("StateMachine: 单帧转移超过 %d 次，丢弃剩余请求" % max_transitions_per_frame)
			_pending.clear()
			return
		var entry: Dictionary[String, Variant] = _pending.pop_front()
		_transitions_this_frame += 1
		_execute(entry["origin"], entry["target"], entry["payload"])


## 解析目标写法并执行转移。
## 支持 [code]"^"[/code]、绝对路径、相对路径与单名冒泡。
func _execute(origin: StateMachine, target: StringName, payload: Variant) -> void:
	# 四种写法："^" 交还父机，"/a/b" 绝对路径，"a/b" 相对路径，单名逐级冒泡。
	if target == &"^":
		_execute_up(origin, target, payload)
		return
	var text := String(target)
	var segments := text.split("/", false)
	if segments.is_empty():
		_reject(target, "路径为空")
		return
	if text.begins_with("/"):
		var absolute_node := _descend(self, _trim_root(segments))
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
	var machine: StateMachine = origin
	while machine != null:
		var child := machine.get_child_state(target)
		if child != null:
			_switch_to(machine, child, target, payload)
			return
		# 单名只在当前区域链上冒泡，并行机的兄弟区域必须写全路径。
		if machine.parallel:
			break
		machine = machine.get_machine()
	_reject(target, "未找到同名状态")


## 处理 [code]"^"[/code]：把控制权交还上一级机器。
## 并行机只重置发起方所在的区域。
func _execute_up(origin: StateMachine, target: StringName, payload: Variant) -> void:
	var parent := origin.get_machine()
	if parent == null:
		_reject(target, "根状态机没有上级可移交")
		return
	if parent.parallel:
		# 并行区域里的 "^" 只重置自己所在的区域，其他区域不受影响。
		var region := parent._region_of(origin)
		if region == null:
			_reject(target, "无法定位所在区域")
			return
		if region is StateMachine:
			var region_initial: SMState = (region as StateMachine).get_initial_child()
			if region_initial != null:
				_switch_region(parent, region_initial, target, payload)
				return
		_restart_region(parent, region, target, payload)
		return
	var initial := parent.get_initial_child()
	if initial == null:
		_reject(target, "上级状态机没有初始子状态")
		return
	_switch_to(parent, initial, target, payload)


## 去掉绝对路径开头的根机名。
## 这样 [method get_state_path] 的结果可以直接粘贴使用。
func _trim_root(segments: PackedStringArray) -> PackedStringArray:
	# 允许直接粘贴 get_state_path() 的结果：开头的根机名可留可省。
	if segments.is_empty():
		return segments
	if StringName(segments[0]) != get_root_machine().get_state_id():
		return segments
	return segments.slice(1)


## 沿路径逐级下钻取到目标状态，中间层级必须是状态机。
func _descend(machine: StateMachine, segments: PackedStringArray) -> SMState:
	if segments.is_empty():
		return null
	# 逐级下钻，中间层级必须是状态机，否则路径无效。
	var cursor := machine.get_child_state(StringName(segments[0]))
	for index in range(1, segments.size()):
		if cursor == null or not cursor is StateMachine:
			return null
		cursor = (cursor as StateMachine).get_child_state(StringName(segments[index]))
	return cursor


## 以 [param host] 为切换点执行一次转移。
## 先剪掉新旧路径的公共祖先，再做守卫预检、退出与进入。
func _switch_to(host: StateMachine, node: SMState, reason: StringName, payload: Variant) -> void:
	if host.parallel:
		_switch_region(host, node, reason, payload)
		return
	var previous: SMState = host._active
	var old_chain := _active_chain(host)
	var old_branch: Array[SMState] = []
	for index in range(1, old_chain.size()):
		old_branch.append(old_chain[index])
	var new_branch := _enter_chain(host, node)
	# 公共前缀表示新旧路径共用的祖先，这部分既不退出也不重新进入。
	var common := 0
	while common < old_branch.size() and common < new_branch.size():
		if old_branch[common] != new_branch[common]:
			break
		common += 1
	# 守卫先行：将要进入的整条链全部通过才动现有状态，避免留下半切换。
	for index in range(common, new_branch.size()):
		var entering_state: SMState = new_branch[index]
		var origin_state: SMState = null
		if index < old_branch.size():
			origin_state = old_branch[index]
		if not entering_state.can_enter(origin_state, payload):
			_reject(reason, "守卫未通过：%s" % entering_state.get_state_path())
			return
	# 从最深的旧状态往上 exit，保证子状态先于父状态退出。
	for index in range(old_branch.size() - 1, common - 1, -1):
		var leaving: SMState = old_branch[index]
		var to_state: SMState = null
		if index < new_branch.size():
			to_state = new_branch[index]
		leaving.exit(to_state, reason)
		if leaving is StateMachine:
			(leaving as StateMachine)._active = null
	host._active = new_branch[0]
	# 共用祖先进化的那一跳也要写回去：common-1 处的机器把激活子状态换成新分支。
	var holder_start := common - 1 if common > 0 else 0
	for index in range(holder_start, new_branch.size() - 1):
		var holder: SMState = new_branch[index]
		if holder is StateMachine:
			(holder as StateMachine)._active = new_branch[index + 1]
	# 再从上往下 enter，保证父状态先于子状态进入。
	for index in range(common, new_branch.size()):
		var entering: SMState = new_branch[index]
		var enter_from: SMState = null
		if index < old_branch.size():
			enter_from = old_branch[index]
		entering.enter(enter_from, payload)
	_record_history(new_branch)
	# 断点检查放在信号之前：命中后状态机已被冻结，面板拿到的是暂停后的快照。
	if ArborMindDebug.is_breaking():
		ArborMindDebug.report_state_enter(new_branch[0])
	state_changed.emit(previous, new_branch[0], reason)


## 上报一次被拒绝的转移。
func _reject(target: StringName, message: String) -> void:
	push_warning("StateMachine: 拒绝转移 %s：%s" % [target, message])
	transition_rejected.emit(target, message)


## 把相对路径补成完整的绝对路径，供 [method is_in] 做前缀匹配。
func _absolute_path(path: String) -> String:
	# 绝对路径按根机解释，相对路径按本机解释，子机内部可以只写短路径。
	var root_path := get_root_machine().get_state_path()
	if path.begins_with("/"):
		if path == root_path or path.begins_with(root_path + "/"):
			return path
		return root_path + path
	return get_state_path() + "/" + path


## 记录这次进入的分支，供 [enum HistoryMode] 恢复使用。
func _record_history(branch: Array[SMState]) -> void:
	# 每台机器记住自己直接子状态的那一跳，DEEP 模式再记下整条尾巴。
	for index in range(0, branch.size() - 1):
		var holder: SMState = branch[index]
		if not holder is StateMachine:
			continue
		var machine := holder as StateMachine
		# 并行机同时有多个区域，历史语义不成立，直接跳过。
		if machine.parallel or machine.history_mode == HistoryMode.NONE:
			continue
		machine._history = branch[index + 1]
		if machine.history_mode == HistoryMode.DEEP:
			machine._history_chain = branch.slice(index + 1)


## 判断历史状态是否仍然挂在当前机器上。
func _is_history_valid(state: SMState) -> bool:
	if state == null or not is_instance_valid(state):
		return false
	if state.get_machine() != self:
		return false
	return not _children_by_id.is_empty()


## 并行启动：按子节点顺序逐个区域建链并进入。
func _start_parallel() -> void:
	# 并行机启动时所有直接子状态同时进入，顺序按场景树里的子节点顺序。
	_regions.clear()
	for region in _ordered_states():
		var branch := _enter_chain(self, region)
		# 先写回每台子机内部的激活子状态，再自上而下 enter。
		for index in range(branch.size() - 1):
			var holder: SMState = branch[index]
			if holder is StateMachine:
				(holder as StateMachine)._active = branch[index + 1]
		for index in range(branch.size()):
			branch[index].enter(null, &"start")
		_regions[region.get_state_id()] = region
	if _regions.is_empty():
		push_error("StateMachine: %s 是并行机，但没有可用的区域" % get_state_path())
		return
	state_changed.emit(null, _ordered_states()[0], &"start")


## 并行退出：反序退出所有区域。
func _stop_parallel() -> void:
	# 退出顺序与进入相反，保证区域先于并行机收尾。
	var roots := _region_roots()
	for index in range(roots.size() - 1, -1, -1):
		var chain := _chain_from(roots[index])
		for cursor in range(chain.size() - 1, -1, -1):
			var state := chain[cursor]
			state.exit(null, &"stop")
			if state is StateMachine:
				(state as StateMachine)._active = null
	_regions.clear()
	_pending.clear()


## 按场景树里的子节点顺序返回直接子状态。
func _ordered_states() -> Array[SMState]:
	# 按场景树顺序返回直接子状态，tick 与 enter/exit 都用这个顺序。
	var states: Array[SMState] = []
	for child in get_children():
		if child is SMState:
			states.append(child as SMState)
	return states


## 返回并行机里已经激活的区域根状态。
func _region_roots() -> Array[SMState]:
	var roots: Array[SMState] = []
	for state in _ordered_states():
		if _regions.has(state.get_state_id()):
			roots.append(state)
	return roots


## 从任意状态向上找到它所属的区域根。
func _region_of(node: SMState) -> SMState:
	# 沿 _machine 往上找，直到某一层的父机就是本机，那一层就是区域根。
	var cursor: SMState = node
	while cursor != null:
		var parent := cursor.get_machine()
		if parent == self:
			return cursor
		cursor = parent
	return null


## 从某个状态一路向下取激活链（含自己）。
func _chain_from(state: SMState) -> Array[SMState]:
	# 返回从给定状态一路向下的激活链（含自己）。
	var chain: Array[SMState] = [state]
	var cursor: SMState = state
	while cursor is StateMachine:
		var machine := cursor as StateMachine
		if machine.parallel:
			chain.append_array(machine._chain_from_active(machine))
			break
		var next: SMState = machine._active
		if next == null:
			break
		chain.append(next)
		cursor = next
	return chain


## 取某个状态下方的激活叶子。[br]
## 并行机取第一个区域。
func _leaf_of(state: SMState) -> SMState:
	var cursor: SMState = state
	while cursor is StateMachine:
		var machine := cursor as StateMachine
		if machine.parallel:
			var regions := machine._region_roots()
			if regions.is_empty():
				break
			cursor = regions[0]
			continue
		var next: SMState = machine._active
		if next == null:
			break
		cursor = next
	return cursor


## 并行机在单个区域内做 LCA 切换，其他区域不受影响。
func _switch_region(
	host: StateMachine,
	node: SMState,
	reason: StringName,
	payload: Variant
) -> void:
	# 并行机里的切换只影响目标状态所在的区域，其他区域保持原样。
	var region := host._region_of(node)
	if region == null:
		_reject(reason, "目标不在任何并行区域里")
		return
	if not host._regions.has(region.get_state_id()):
		_reject(reason, "并行区域 %s 尚未激活" % region.get_state_id())
		return
	var previous_leaf := host._leaf_of(region)
	var old_branch := host._chain_from(region)
	var new_branch := _enter_chain(host, node)
	if new_branch.is_empty() or new_branch[0] != region:
		_reject(reason, "并行区域路径无法解析")
		return
	# 公共前缀表示新旧路径共用的祖先，这部分既不退出也不重新进入。
	var common := 0
	while common < old_branch.size() and common < new_branch.size():
		if old_branch[common] != new_branch[common]:
			break
		common += 1
	for index in range(common, new_branch.size()):
		var entering_state: SMState = new_branch[index]
		var origin_state: SMState = null
		if index < old_branch.size():
			origin_state = old_branch[index]
		if not entering_state.can_enter(origin_state, payload):
			_reject(reason, "守卫未通过：%s" % entering_state.get_state_path())
			return
	for index in range(old_branch.size() - 1, common - 1, -1):
		var leaving: SMState = old_branch[index]
		var to_state: SMState = null
		if index < new_branch.size():
			to_state = new_branch[index]
		leaving.exit(to_state, reason)
		if leaving is StateMachine:
			(leaving as StateMachine)._active = null
	var holder_start := common - 1 if common > 0 else 0
	for index in range(holder_start, new_branch.size() - 1):
		var holder: SMState = new_branch[index]
		if holder is StateMachine:
			(holder as StateMachine)._active = new_branch[index + 1]
	for index in range(common, new_branch.size()):
		var entering: SMState = new_branch[index]
		var enter_from: SMState = null
		if index < old_branch.size():
			enter_from = old_branch[index]
		entering.enter(enter_from, payload)
	if ArborMindDebug.is_breaking():
		ArborMindDebug.report_state_enter(new_branch[0])
	state_changed.emit(previous_leaf, new_branch[0], reason)


## 并行重新进入某个区域，从该区域的起始状态重来。
func _restart_region(
	host: StateMachine,
	region: SMState,
	reason: StringName,
	payload: Variant
) -> void:
	# 区域根是普通状态（或没有子状态）时，直接退出再进入整条链。
	var chain := host._chain_from(region)
	for index in range(chain.size() - 1, -1, -1):
		var leaving: SMState = chain[index]
		leaving.exit(null, reason)
		if leaving is StateMachine:
			(leaving as StateMachine)._active = null
	var branch := host._enter_chain(host, region)
	for state in branch:
		if not state.can_enter(null, payload):
			_reject(reason, "守卫未通过：%s" % state.get_state_path())
			return
	for state in branch:
		state.enter(null, payload)
	host._regions[region.get_state_id()] = region
	if ArborMindDebug.is_breaking():
		ArborMindDebug.report_state_enter(region)
	state_changed.emit(region, region, reason)
