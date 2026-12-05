@tool
@icon("uid://butefabyckp1p")
class_name BTFailer
extends BTDecorator


##
## 失败器。
##
## 无论子节点成功与否都返回 [code]FAILURE[/code]，[code]RUNNING[/code] 原样返回。[br]
## 常用于「这一支必须失败」的兜底分支。
##


## 覆写基类：把子节点的成功改写成失败。
func tick(delta: float) -> BTNode.Status:
	var child := get_child_node()
	if child == null:
		return BTNode.Status.FAILURE
	var status := child._tick_tracked(delta)
	if status == BTNode.Status.RUNNING:
		return BTNode.Status.RUNNING
	return BTNode.Status.FAILURE
