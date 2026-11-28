@abstract
class_name BTNode
extends Node


##
## 行为树节点基类。
##
## 统一定义状态码、tick 契约与运行生命周期。
## 组合、装饰、叶子节点都继承本类，状态码全树只在这里定义一次。
##


## 节点执行结果。
enum Status {
	SUCCESS,
	FAILURE,
	RUNNING,
}


## 所属行为树，由根节点收集子节点时写入。
var _tree: BehaviorTree = null


## 在编辑器中给出结构提示；对子节点有要求的节点覆写本方法。
func _get_configuration_warnings() -> PackedStringArray:
	return PackedStringArray()


## 返回所属行为树；未挂到树上时为 null。
func get_behavior_tree() -> BehaviorTree:
	return _tree


## 返回行为树绑定的角色节点；未配置时为 null。
func get_actor() -> Node:
	if _tree == null:
		return null
	return _tree.actor


## 返回行为树绑定的黑板；未配置时为 null。
func get_blackboard() -> Blackboard:
	if _tree == null:
		return null
	return _tree.get_blackboard()


## 返回直接的 BTNode 子节点列表，非行为树节点会被忽略。
func get_child_nodes() -> Array[BTNode]:
	var nodes: Array[BTNode] = []
	for child in get_children():
		if child is BTNode:
			nodes.append(child as BTNode)
	return nodes


## 执行一次 tick 并返回状态码；组合、装饰、叶子节点均覆写本方法。
func tick(_delta: float) -> Status:
	return Status.FAILURE


## 每次被 tick 前调用，用于播放动画、申请寻路这类一次性准备。
func before_run() -> void:
	pass


## 每次 tick 结束后调用；与 before_run 成对，用于收尾。
func after_run() -> void:
	pass


## 中断本节点；组合与装饰节点需要继续向下传播。
func interrupt() -> void:
	pass


## 清空内部记忆，让下一次 tick 从头开始。
func restart() -> void:
	pass
