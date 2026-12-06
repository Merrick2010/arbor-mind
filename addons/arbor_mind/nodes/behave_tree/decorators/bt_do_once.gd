@tool
@icon("uid://d7yybrhfmdtn")
class_name BTDoOnce
extends BTDecorator


##
## 只做一次。
##
## 子节点第一次出结果后就记住它，之后直接返回同一个状态，不再执行子节点。[br]
## 适合"进门开灯""第一次见到玩家时喊叫"这种只该发生一次的动作。
##


## 记住的结果，第一次结束后才有意义。
var _result: BTNode.Status = BTNode.Status.FAILURE

## 是否已经成功执行过一次。
var _finished: bool = false


## 覆写基类：忘掉上一次的结果。
func restart() -> void:
	_finished = false
	_result = BTNode.Status.FAILURE
	super.restart()


## 覆写基类：第一次驱动子节点，之后直接复用结果。
func tick(delta: float) -> BTNode.Status:
	if _finished:
		return _result
	var child := get_child_node()
	if child == null:
		return BTNode.Status.FAILURE
	var status := child._tick_tracked(delta)
	if status == BTNode.Status.RUNNING:
		return BTNode.Status.RUNNING
	_finished = true
	_result = status
	return status
