@icon("uid://bno11nuxes0dj")
class_name BehaviorTree
extends Node


##
## 行为树根节点。
##
## 负责收集唯一的根子节点、按固定频率驱动、对外暴露运行状态。
## 单独使用时挂在场景里自行运行；被 BTState 持有时关闭自驱，改由状态推进。
##


## 整棵树跑完（非 RUNNING）时发出，status 为最终状态码。
signal tree_finished(status: int)


## 驱动线程。
enum ProcessThread {
	IDLE, ## 跟随空闲帧推进，默认选项。
	PHYSICS, ## 跟随物理帧推进，适合移动类 AI。
	MANUAL, ## 不自动推进，只由外部调用 advance。
}


## 行为树作用的角色节点，任务里需要的状态都挂在它身上。
@export var actor: Node = null

## 共享黑板；为空时自动新建一份。
@export var blackboard: Blackboard = null

## 是否启用自动驱动；MANUAL 线程下只响应手动调用。
@export var enabled: bool = true

## tick 频率（Hz）；0 表示每帧都跑。
@export var tick_rate: float = 10.0

## 用哪个线程驱动。
@export var process_thread: ProcessThread = ProcessThread.IDLE


## 根节点。
var _root: BTNode = null

## 最近一次执行得到的最终状态码。
var _last_status: BTNode.Status = BTNode.Status.FAILURE

## 距下一次 tick 的累计时间。
var _accumulator: float = 0.0


func _ready() -> void:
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
	if process_thread == ProcessThread.IDLE:
		advance(delta)


func _physics_process(delta: float) -> void:
	if process_thread == ProcessThread.PHYSICS:
		advance(delta)


## 在编辑器中提示根节点数量。
func _get_configuration_warnings() -> PackedStringArray:
	# Node 的同名虚函数没有脚本实现，无法用 super 调用，这里从空列表开始收集。
	var warnings := PackedStringArray()
	var roots := 0
	for child in get_children():
		if child is BTNode:
			roots += 1
	if roots == 0:
		warnings.append("行为树需要一个根节点。")
	elif roots > 1:
		warnings.append("行为树只能有一个根节点，多余节点会被忽略。")
	return warnings


## 推进一个时间片；按 tick_rate 累积，未到间隔时直接返回。
func advance(delta: float) -> void:
	if not enabled:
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


## 立即执行一次 tick，不考虑频率。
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


## 重置整棵树，使下一次 tick 从头开始。
func restart() -> void:
	if _root != null:
		_root.restart()
	_last_status = BTNode.Status.FAILURE
	_accumulator = 0.0


## 返回共享黑板；首次访问时自动创建，供节点在 _ready 之前也能取用。
func get_blackboard() -> Blackboard:
	if blackboard == null:
		blackboard = Blackboard.new()
	return blackboard


## 返回根节点；尚未收集时返回 null。
func get_root_node() -> BTNode:
	_ensure_root()
	return _root


## 返回最近一次执行得到的状态码。
func get_last_status() -> BTNode.Status:
	return _last_status


## 返回当前正在运行的最深节点；整棵树未在运行时返回 null。
func find_running_node() -> BTNode:
	_ensure_root()
	if _root == null or _last_status != BTNode.Status.RUNNING:
		return null
	return _find_running(_root)


## 首次访问时补收集根节点：用脚本搭树时 _ready 可能晚于第一次 advance。
func _ensure_root() -> void:
	if _root == null:
		_collect_root()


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


func _bind_tree(node: BTNode) -> void:
	# 递归下发所属树，节点据此访问 actor 与黑板。
	node._tree = self
	for child in node.get_child_nodes():
		_bind_tree(child)


func _find_running(node: BTNode) -> BTNode:
	if node is BTComposite:
		var composite := node as BTComposite
		var children := composite.get_child_nodes()
		var index := composite.get_running_index()
		if index >= 0 and index < children.size():
			return _find_running(children[index])
	return node


func _apply_process_thread() -> void:
	set_process(process_thread == ProcessThread.IDLE)
	set_physics_process(process_thread == ProcessThread.PHYSICS)
