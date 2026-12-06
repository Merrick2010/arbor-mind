@tool
@icon("uid://msj4uqfl8scg")
class_name BTState
extends SMState


##
## 行为树状态。
##
## 进入时重启子行为树，树跑完后按结果发起转移。[br]
## 这样一台状态机里可以同时存在简单状态和完整的行为树状态。
##


## 行为树返回 [code]SUCCESS[/code] 时要转移到的目标。[br]
## 留空则停留。
@export var success_target: StringName = &"":
	set(value):
		success_target = value
		ArborMindStructure.refresh_warnings(self)

## 行为树返回 [code]FAILURE[/code] 时要转移到的目标。[br]
## 留空则停留。
@export var failure_target: StringName = &"":
	set(value):
		failure_target = value
		ArborMindStructure.refresh_warnings(self)

## 进入时是否重启行为树。
@export var restart_on_enter: bool = true


## 本状态驱动的行为树。
var _tree: BehaviorTree = null


## 检查结构与配置问题，供编辑器在场景树里提示。
func _get_configuration_warnings() -> PackedStringArray:
	return ArborMindStructure.check_bt_state(self)


## 进入状态：接管行为树并重置运行态。
func enter(from: SMState, payload: Variant) -> void:
	_tree = _find_tree()
	if _tree == null:
		push_error("BTState: 状态 %s 下没有 BehaviorTree 子节点" % get_state_path())
		return
	# 优先共用状态机的黑板，让状态与行为树看到同一份数据。
	var board := get_blackboard()
	if board != null:
		_tree.blackboard = board
	if restart_on_enter:
		_tree.restart()
	super(from, payload)


## 退出状态：中断行为树，避免残留的 [code]RUNNING[/code] 节点继续推进。
func exit(to: SMState, reason: StringName) -> void:
	if _tree != null:
		_tree.interrupt()
	super(to, reason)


## 逻辑帧：推进行为树，跑完后按结果发起转移。
func tick(delta: float) -> void:
	if _tree == null:
		return
	_tree.advance(delta)
	var status := _tree.get_last_status()
	if status == BTNode.Status.RUNNING:
		return
	var target := success_target
	if status != BTNode.Status.SUCCESS:
		target = failure_target
	if target != &"":
		request_transition(target)


## 取第一个子行为树。
func _find_tree() -> BehaviorTree:
	for child in get_children():
		if child is BehaviorTree:
			return child as BehaviorTree
	return null
