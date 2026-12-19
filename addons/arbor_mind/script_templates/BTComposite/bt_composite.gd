@tool
extends BTComposite


##
## 自定义组合节点。
##
## 按顺序驱动子节点。[br]
## 覆写两个钩子决定何时提前收尾，以及全部子节点走完后的结果。
##


## 覆写基类：子节点返回该状态时提前收尾。
func _stop_status() -> BTNode.Status:
	return BTNode.Status.FAILURE


## 覆写基类：全部子节点走完后的最终状态。
func _completed_status() -> BTNode.Status:
	return BTNode.Status.SUCCESS
