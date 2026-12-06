@tool
@icon("uid://bno11nuxes0dj")
class_name BehaviorTree
extends Node


##
## 行为树根节点。
##
## 负责收集唯一的根子节点、按固定频率驱动、对外暴露运行状态。[br]
## 单独使用时挂在场景里自行运行。[br]
## 被 BTState 持有时关闭自驱，改由状态推进。
##


## 整棵树跑完（非 [code]RUNNING[/code]）时发出。[br]
## [param status] 为最终状态码。
signal tree_finished(status: int)


## 枚举：驱动行为树的线程。
enum ProcessThread {
	IDLE, ## 跟随空闲帧推进，默认选项。
	PHYSICS, ## 跟随物理帧推进，适合移动类 AI。
	MANUAL, ## 不自动推进，只由外部调用 advance。
}


## 行为树作用的角色节点，任务里需要的状态都挂在它身上。
@export var actor: Node = null

## 共享黑板。[br]
## 为空时自动新建一份。
@export var blackboard: Blackboard = null

## 是否启用自动驱动。[br]
## MANUAL 线程下只响应手动调用。
@export var enabled: bool = true

## [code]tick[/code] 频率（Hz）。[br]
## 0 表示每帧都跑。
@export var tick_rate: float = 10.0

## 用哪个线程驱动。
@export var process_thread: ProcessThread = ProcessThread.IDLE


## 行为树的根节点，由第一个 BTNode 子节点确定。
var _root: BTNode = null

## 最近一次执行得到的最终状态码。
var _last_status: BTNode.Status = BTNode.Status.FAILURE

## 距下一次 [code]tick[/code] 的累计时间。
var _accumulator: float = 0.0

## 调试器暂停标记，为 true 时 [code]advance[/code] 直接返回。
var _debug_paused: bool = false


##
## 进入场景树时挂上结构监听。
##
## 编辑器里子节点的增减会让父节点的警告变化，需要在变化后主动重算。
func _enter_tree() -> void:
	if not Engine.is_editor_hint():
		return
	if not child_entered_tree.is_connected(_on_child_changed):
		child_entered_tree.connect(_on_child_changed)
		child_exiting_tree.connect(_on_child_changed)
		renamed.connect(_on_renamed)
	ArborMindStructure.refresh_warnings(self)


func _ready() -> void:
	# 编辑器里只读结构即可，不自动驱动，避免编辑场景时跑逻辑。
	if Engine.is_editor_hint():
		set_process(false)
		set_physics_process(false)
		return
	# 调试器连接时才创建上报中枢，正式包里这一次调用会立刻返回。
	ArborMindDebug.ensure_runtime()
	get_blackboard()
	_ensure_root()
	# 由外层状态机驱动时关闭自身驱动，避免同一棵树被 tick 两次。
	if get_parent() is SMState:
		set_process(false)
		set_physics_process(false)
		return
	_apply_process_thread()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if process_thread == ProcessThread.IDLE:
		advance(delta)


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if process_thread == ProcessThread.PHYSICS:
		advance(delta)


## 在编辑器中提示根节点数量。
func _get_configuration_warnings() -> PackedStringArray:
	# 规则集中在结构检查里，编辑器里的占位实例也能按属性算出来。
	return ArborMindStructure.check_behavior_tree(self)


## 推进一个时间片。[br]
## 按 [code]tick_rate[/code] 累积，未到间隔时直接返回。
func advance(delta: float) -> void:
	if _debug_paused or not enabled:
		return
	_ensure_root()
	if _root == null:
		return
	if tick_rate <= 0.0:
		run_once(delta)
		return
	_accumulator += delta
	var interval := 1.0 / tick_rate
	while _accumulator >= interval:
		_accumulator -= interval
		run_once(interval)


## 立即执行一次 [code]tick[/code]，不考虑频率。
func run_once(delta: float) -> void:
	_ensure_root()
	if _root == null:
		return
	_root.before_run()
	_last_status = _root._tick_tracked(delta)
	_root.after_run()
	if _last_status != BTNode.Status.RUNNING:
		tree_finished.emit(int(_last_status))


## 中断整棵树并清空运行态。
func interrupt() -> void:
	if _root == null:
		return
	_root.interrupt()
	_last_status = BTNode.Status.FAILURE


## 重置整棵树，使下一次 [code]tick[/code] 从头开始。
func restart() -> void:
	if _root != null:
		_root.restart()
	_last_status = BTNode.Status.FAILURE
	_accumulator = 0.0


## 设置调试暂停。[br]
## 暂停只拦住自动与手动推进，不影响游戏主循环。
func set_debug_paused(value: bool) -> void:
	_debug_paused = value


## 是否处于调试断点造成的暂停。
func is_debug_paused() -> bool:
	return _debug_paused


## 返回共享黑板。[br]
## 首次访问时自动创建，供节点在 _ready 之前也能取用。
func get_blackboard() -> Blackboard:
	if blackboard == null:
		blackboard = Blackboard.new()
	return blackboard


## 返回根节点。[br]
## 尚未收集时返回 null。
func get_root_node() -> BTNode:
	_ensure_root()
	return _root


## 返回最近一次执行得到的状态码。
func get_last_status() -> BTNode.Status:
	return _last_status


## 返回当前正在运行的最深节点。[br]
## 整棵树未在运行时返回 null。
func find_running_node() -> BTNode:
	_ensure_root()
	if _root == null or _last_status != BTNode.Status.RUNNING:
		return null
	return _find_running(_root)


## 首次访问时补收集根节点：用脚本搭树时 _ready 可能晚于第一次 advance。
func _ensure_root() -> void:
	if _root == null:
		_collect_root()


## 取第一个行为树子节点作为根，并完成绑定。
func _collect_root() -> void:
	# 取第一个 BTNode 子节点作为根，其余节点由编辑器警告提示。
	_root = null
	for child in get_children():
		if child is BTNode:
			_root = child as BTNode
			break
	if _root == null:
		return
	_bind_tree(_root)


## 递归把树自身的引用写进每个节点。
func _bind_tree(node: BTNode) -> void:
	# 编辑器里子节点可能是占位实例，属性写不进去，等运行时再绑定。
	if Engine.is_editor_hint():
		return
	# 递归下发所属树，节点据此访问 actor 与黑板。
	node._tree = self
	for child in node.get_child_nodes():
		_bind_tree(child)


## 沿运行索引递归下钻，找到真正在跑的叶子。
func _find_running(node: BTNode) -> BTNode:
	if node is BTComposite:
		var composite := node as BTComposite
		var children := composite.get_child_nodes()
		var index := composite.get_running_index()
		if index >= 0 and index < children.size():
			return _find_running(children[index])
	return node


## 按 [member process_thread] 选择驱动方式。
func _apply_process_thread() -> void:
	set_process(process_thread == ProcessThread.IDLE)
	set_physics_process(process_thread == ProcessThread.PHYSICS)


## 子节点增减或移出场景树后重算本节点的警告。
func _on_child_changed(_node: Node) -> void:
	ArborMindStructure.refresh_warnings(self)


## 重命名后重算本节点的警告，因为标识会回退到节点名。
func _on_renamed() -> void:
	ArborMindStructure.refresh_warnings(self)
