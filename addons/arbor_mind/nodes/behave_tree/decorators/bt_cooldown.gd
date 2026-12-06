@tool
@icon("uid://c6v022qytppy4")
class_name BTCooldown
extends BTDecorator


##
## 冷却器。
##
## 子节点成功后进入冷却，冷却期间直接返回 [code]FAILURE[/code] 且不执行子节点。[br]
## 适合「每两秒最多攻击一次」这类节流。
##


## 子节点成功后要冷却的时长，单位秒。
@export var cooldown_seconds: float = 1.0


## 剩余冷却时间。
var _remaining: float = 0.0


## 覆写基类：清空冷却。
func restart() -> void:
	_remaining = 0.0
	super.restart()


## 覆写基类：冷却未结束时短路返回失败。
func tick(delta: float) -> BTNode.Status:
	var child := get_child_node()
	if child == null:
		return BTNode.Status.FAILURE
	if _remaining > 0.0:
		_remaining -= delta
		return BTNode.Status.FAILURE
	var status := child._tick_tracked(delta)
	if status == BTNode.Status.SUCCESS:
		_remaining = cooldown_seconds
	return status
