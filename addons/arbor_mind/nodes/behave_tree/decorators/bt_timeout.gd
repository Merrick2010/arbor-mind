@tool
@icon("uid://tqq1pfwqh2an")
class_name BTTimeout
extends BTDecorator


##
## 超时器。
##
## 子节点在限定时间内没结束就中断它，并按配置返回成功或失败。[br]
## 用于给"等待型"行为兜底，避免怪物站在门口一直等。
##


## 允许子节点运行的时间，单位秒。[br]
## 小于等于 0 表示不限时。
@export var timeout_seconds: float = 1.0

## 超时后返回成功还是失败。
@export var succeed_on_timeout: bool = false


## 当前这一轮已经消耗的时间。
var _elapsed: float = 0.0


## 覆写基类：清空计时。
func restart() -> void:
	_elapsed = 0.0
	super.restart()


## 覆写基类：累计时间，超时就中断子节点。
func tick(delta: float) -> BTNode.Status:
	var child := get_child_node()
	if child == null:
		return BTNode.Status.FAILURE
	if _is_expired():
		child.interrupt()
		_elapsed = 0.0
		return _timeout_status()
	var status := child._tick_tracked(delta)
	if status == BTNode.Status.RUNNING:
		_elapsed += delta
		if _is_expired():
			child.interrupt()
			_elapsed = 0.0
			return _timeout_status()
		return BTNode.Status.RUNNING
	_elapsed = 0.0
	return status


## 返回是否已经超时。
func _is_expired() -> bool:
	if timeout_seconds <= 0.0:
		return false
	return _elapsed >= timeout_seconds


## 返回超时应该给出的状态码。
func _timeout_status() -> BTNode.Status:
	if succeed_on_timeout:
		return BTNode.Status.SUCCESS
	return BTNode.Status.FAILURE
