@tool
@icon("uid://duhlnp07isx55")
@abstract
class_name BTNode
extends Node


##
## 行为树节点基类。
##
## 统一定义状态码、[code]tick[/code] 契约与运行生命周期。[br]
## 组合、装饰、叶子节点都继承本类，状态码全树只在这里定义一次。
##


## 节点执行结果。
enum Status {
	SUCCESS, ## 本节点已完成，且结果成功。
	FAILURE, ## 本节点已完成，且结果失败。
	RUNNING, ## 本节点尚未完成，下一次 tick 继续。
}


## 枚举：条件中止模式。[br]
## NONE 关闭；SELF 自身观察条件失效时中止自己；[br]
## LOWER_PRIORITY 前序兄弟的观察条件成立时中止后面正在运行的分支；BOTH 两者都开。
enum AbortMode {
	NONE, ## 不做条件中止。
	SELF, ## 观察条件失效时中止自己。
	LOWER_PRIORITY, ## 高优先级兄弟的观察条件成立时中止低优先级分支。
	BOTH, ## 同时启用两种中止。
}


## 本节点的条件中止方式。[br]
## 由组合节点、装饰节点或叶子节点自己声明。
@export var abort_mode: AbortMode = AbortMode.NONE

## 观察条件：判定本节点是否该被中止。[br]
## 留空时自动取子树里的第一个 BTCondition。
@export var observer: BTCondition = null

## 所属行为树，由根节点收集子节点时写入。
var _tree: BehaviorTree = null

## 最近一次 [code]tick[/code] 得到的状态码。[br]
## -1 表示该节点还没有执行过，仅供调试界面读取。
var _debug_status: int = -1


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


## 在编辑器中给出结构提示。[br]
## 对子节点有要求的节点覆写本方法。
func _get_configuration_warnings() -> PackedStringArray:
	return PackedStringArray()


## 返回所属行为树。[br]
## 未挂到树上时为 null。
func get_behavior_tree() -> BehaviorTree:
	return _tree


## 返回行为树绑定的角色节点。[br]
## 未配置时为 null。
func get_actor() -> Node:
	if _tree == null:
		return null
	return _tree.actor


## 返回行为树绑定的黑板。[br]
## 未配置时为 null。
func get_blackboard() -> Blackboard:
	if _tree == null:
		return null
	return _tree.get_blackboard()


## 编译一段条件表达式，变量表固定为 actor 与 blackboard。[br]
## 语法错误时返回 null，调用方按条件不成立处理。
static func compile_expression(source: String) -> Expression:
	var trimmed := source.strip_edges()
	if trimmed.is_empty():
		return null
	var compiled := Expression.new()
	var variables := PackedStringArray(["actor", "blackboard"])
	if compiled.parse(trimmed, variables) != OK:
		return null
	return compiled


## 用本节点所在树的 actor 与黑板求值。[br]
## 表达式未编译时返回 null。
func evaluate_expression(compiled: Expression) -> Variant:
	if compiled == null:
		return null
	return compiled.execute([get_actor(), get_blackboard()])


## 返回直接的 BTNode 子节点列表，非行为树节点会被忽略。
func get_child_nodes() -> Array[BTNode]:
	var nodes: Array[BTNode] = []
	for child in get_children():
		if child is BTNode:
			nodes.append(child as BTNode)
	return nodes


## 执行一次 [code]tick[/code] 并返回状态码。[br]
## 组合、装饰、叶子节点均覆写本方法。
func tick(_delta: float) -> Status:
	return Status.FAILURE


## 执行一次 [code]tick[/code] 并记录状态码。[br]
## 父节点驱动子节点时走这里，调试界面才能读到结果。[br]
## 启用 SELF 中止且观察条件失效时，会先中断自己再返回失败。
func _tick_tracked(delta: float) -> Status:
	if ArborMindDebug.is_breaking():
		ArborMindDebug.report_node_tick(self)
	if should_abort_self():
		interrupt()
		restart()
		_debug_status = int(Status.FAILURE)
		return Status.FAILURE
	var status := tick(delta)
	_debug_status = int(status)
	return status


## 返回最近一次 [code]tick[/code] 的状态码。[br]
## -1 表示该节点还没有执行过。
func get_debug_status() -> int:
	return _debug_status


## 每次被 [code]tick[/code] 前调用，用于播放动画、申请寻路这类一次性准备。
func before_run() -> void:
	pass


## 每次 [code]tick[/code] 结束后调用。[br]
## 与 before_run 成对，用于收尾。
func after_run() -> void:
	pass


## 本节点是否应因自身观察条件失效而中止。[br]
## 只有 SELF / BOTH 模式会触发，条件节点自身不参与判定。
func should_abort_self() -> bool:
	if abort_mode != AbortMode.SELF and abort_mode != AbortMode.BOTH:
		return false
	if self is BTCondition:
		return false
	var condition := find_observer()
	if condition == null:
		return false
	return not condition.evaluate()


## 返回本节点使用的观察条件。[br]
## 优先用 observer 槽，留空时在自身子树里找第一个 BTCondition。
func find_observer() -> BTCondition:
	if observer != null and is_instance_valid(observer):
		return observer
	return _find_condition(self)


## 观察条件是否成立。[br]
## 没有观察条件时返回 false，表示不构成中止依据。
func observer_passes() -> bool:
	var condition := find_observer()
	if condition == null or condition == self:
		return false
	return condition.evaluate()


## 中断本节点，由组合节点或调试命令调用。[br]
## 组合与装饰节点需要继续向下传播。
func interrupt() -> void:
	pass


## 清空内部记忆，让下一次 [code]tick[/code] 从头开始。
func restart() -> void:
	pass


## 子节点增减或移出场景树后重算本节点的警告。
func _on_child_changed(_node: Node) -> void:
	ArborMindStructure.refresh_warnings(self)


## 重命名后重算本节点的警告，因为标识会回退到节点名。
func _on_renamed() -> void:
	ArborMindStructure.refresh_warnings(self)


## 先找直接子节点里的条件，再递归更深层。
func _find_condition(node: Node) -> BTCondition:
	# 先找直接子节点，保证靠近自己的条件优先；找不到再往下递归。
	for child in node.get_children():
		if child is BTCondition:
			return child as BTCondition
	for child in node.get_children():
		if child is BTNode:
			var found := _find_condition(child)
			if found != null:
				return found
	return null
