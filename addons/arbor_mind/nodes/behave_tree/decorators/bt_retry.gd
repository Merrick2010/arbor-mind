@tool
@icon("uid://dqj4mt642rkar")
class_name BTRetry
extends BTDecorator


##
## 重试器。
##
## 子节点失败时自动重跑，达到次数上限后才向上报告失败。[br]
## [code]max_attempts[/code] 为 0 表示不限次数，[b]务必[/b]配合冷却或超时使用。
##


## 最多尝试次数，0 表示不限。[br]
## 0 表示不限。
@export var max_attempts: int = 3


## 已累计的失败次数。
var _attempts: int = 0


## 覆写基类：重置计数。
func restart() -> void:
	_attempts = 0
	super.restart()


## 覆写基类：失败后重试子节点。
func tick(delta: float) -> BTNode.Status:
	var child := get_child_node()
	if child == null:
		return BTNode.Status.FAILURE
	var status := child._tick_tracked(delta)
	if status == BTNode.Status.RUNNING:
		return BTNode.Status.RUNNING
	if status == BTNode.Status.SUCCESS:
		_attempts = 0
		return BTNode.Status.SUCCESS
	_attempts += 1
	if max_attempts > 0 and _attempts >= max_attempts:
		_attempts = 0
		return BTNode.Status.FAILURE
	# 让下一帧从头重来。
	child.restart()
	return BTNode.Status.RUNNING
