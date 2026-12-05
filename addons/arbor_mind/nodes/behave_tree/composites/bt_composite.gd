@tool
@icon("uid://8rt725aock7a")
@abstract
class_name BTComposite
extends BTNode


##
## 组合节点基类。
##
## 按顺序驱动子节点，用 [code]reactive[/code] 一个开关表达两套语义：[br]
## 关闭时记住续跑位置，等价于经典 Sequence/Selector。[br]
## 打开时每帧从头评估，等价于带守卫的响应式版本。
##


## 是否每帧从头重新评估。[br]
## 关闭时保留续跑位置。
@export var reactive: bool = false


## 续跑位置：非响应式时下一次 [code]tick[/code] 从这里开始。
var _cursor: int = 0

## 当前仍在运行的子节点索引。[br]
## -1 表示没有。
var _running_index: int = -1


## 在编辑器中提示缺少子节点。
func _get_configuration_warnings() -> PackedStringArray:
	return ArborMindStructure.check_composite(self)


## 覆写基类：依次执行子节点，遇到 _stop_status 提前收尾。
func tick(delta: float) -> BTNode.Status:
	var children := get_child_nodes()
	if children.is_empty():
		return BTNode.Status.FAILURE
	var previous_running := _running_index
	# 响应式每帧从头评估，非响应式从上次的续跑位置开始。
	var index := 0
	if not reactive:
		index = _running_index if _running_index >= 0 else _cursor
	_running_index = -1
	while index < children.size():
		var status := children[index]._tick_tracked(delta)
		if status == BTNode.Status.RUNNING:
			_interrupt_stale(children, previous_running, index)
			_running_index = index
			return BTNode.Status.RUNNING
		if status == _stop_status():
			_interrupt_stale(children, previous_running, -1)
			_cursor = 0
			return status
		index += 1
		if not reactive:
			_cursor = index
	_cursor = 0
	return _completed_status()


## 覆写基类：中断仍在运行的子节点。
func interrupt() -> void:
	var children := get_child_nodes()
	if _running_index >= 0 and _running_index < children.size():
		children[_running_index].interrupt()
	_running_index = -1


## 覆写基类：清空续跑位置并递归重置子节点。
func restart() -> void:
	_cursor = 0
	_running_index = -1
	for child in get_child_nodes():
		child.restart()


## 返回仍处于运行状态的子节点索引。[br]
## 没有时返回 -1。
func get_running_index() -> int:
	return _running_index


## 子节点返回该状态时提前收尾：Sequence 用 [code]FAILURE[/code]，Selector 用 [code]SUCCESS[/code]。
func _stop_status() -> BTNode.Status:
	return BTNode.Status.FAILURE


## 全部子节点走完后的最终状态：Sequence 为 [code]SUCCESS[/code]，Selector 为 [code]FAILURE[/code]。
func _completed_status() -> BTNode.Status:
	return BTNode.Status.FAILURE


func _interrupt_stale(children: Array[BTNode], previous: int, keep: int) -> void:
	# 上一个仍在运行的节点如果已经不在当前位置，说明它被新的分支取代了。
	if previous < 0 or previous >= children.size() or previous == keep:
		return
	children[previous].interrupt()
