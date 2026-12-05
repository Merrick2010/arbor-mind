@tool
@icon("uid://ny76t86ta0n4")
class_name BTInverter
extends BTDecorator


##
## 反相器。
##
## [code]SUCCESS[/code] 与 [code]FAILURE[/code] 互换，[code]RUNNING[/code] 原样返回。
##


## 覆写基类：取反子节点结果。
func tick(delta: float) -> BTNode.Status:
	var child := get_child_node()
	if child == null:
		return BTNode.Status.FAILURE
	var status := child._tick_tracked(delta)
	if status == BTNode.Status.SUCCESS:
		return BTNode.Status.FAILURE
	if status == BTNode.Status.FAILURE:
		return BTNode.Status.SUCCESS
	return BTNode.Status.RUNNING
