@icon("uid://cq5o35ody6sv0")
class_name BTParallel
extends BTNode


##
## 并行节点。
##
## 同一帧驱动全部子节点，用于「边走边看」这类同时进行的任务。
## 任一子节点失败即整体失败并中断其余分支；成功条件由 require_all 决定。
##


## 是否要求全部子节点成功；关闭时任一成功即可。
@export var require_all: bool = true


## 检查结构与配置问题，供编辑器在场景树里提示。
func _get_configuration_warnings() -> PackedStringArray:
	var warnings := super._get_configuration_warnings()
	if get_child_nodes().is_empty():
		warnings.append("并行节点至少需要一个子节点。")
	return warnings


## 覆写基类：同一帧推进所有子节点。
func tick(delta: float) -> BTNode.Status:
	var children := get_child_nodes()
	if children.is_empty():
		return BTNode.Status.FAILURE
	var successes := 0
	var running := 0
	for child in children:
		var status := child._tick_tracked(delta)
		if status == BTNode.Status.FAILURE:
			_interrupt_others(children, child)
			return BTNode.Status.FAILURE
		if status == BTNode.Status.RUNNING:
			running += 1
		else:
			successes += 1
	if require_all:
		if running > 0:
			return BTNode.Status.RUNNING
		return BTNode.Status.SUCCESS
	if successes > 0:
		return BTNode.Status.SUCCESS
	return BTNode.Status.RUNNING


## 覆写基类：中断全部子节点。
func interrupt() -> void:
	for child in get_child_nodes():
		child.interrupt()


## 覆写基类：重置全部子节点。
func restart() -> void:
	for child in get_child_nodes():
		child.restart()


func _interrupt_others(children: Array[BTNode], failed: BTNode) -> void:
	# 一个分支失败时，其余并行分支不再有意义，先收尾再向上报告。
	for child in children:
		if child != failed:
			child.interrupt()
