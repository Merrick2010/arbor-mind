@tool
@icon("uid://cyallwnxhev3a")
class_name BTRepeater
extends BTDecorator


##
## 重复器。
##
## 把子节点连续执行指定次数，期间持续返回 [code]RUNNING[/code]。[br]
## [code]repeat_times[/code] 为 0 表示无限重复，配合选择器可实现循环巡逻。
##


## 重复次数，0 表示无限重复。[br]
## 0 表示无限。
@export var repeat_times: int = 0


## 已完成的次数。
var _completed: int = 0


## 覆写基类：重置计数。
func restart() -> void:
	_completed = 0
	super.restart()


## 覆写基类：按次数重复执行子节点。
func tick(delta: float) -> BTNode.Status:
	var child := get_child_node()
	if child == null:
		return BTNode.Status.FAILURE
	if repeat_times > 0 and _completed >= repeat_times:
		return BTNode.Status.SUCCESS
	var status := child._tick_tracked(delta)
	if status == BTNode.Status.RUNNING:
		return BTNode.Status.RUNNING
	if status == BTNode.Status.FAILURE:
		_completed = 0
		return BTNode.Status.FAILURE
	_completed += 1
	if repeat_times > 0 and _completed >= repeat_times:
		return BTNode.Status.SUCCESS
	# 还没到次数，让父节点下一帧继续驱动。
	return BTNode.Status.RUNNING
