@tool
extends BTDecorator


##
## 自定义装饰节点。
##
## 包装唯一子节点并改变它的结果。[br]
## 在 [method tick] 里驱动子节点，中断与重置由基类统一向下传播。
##


## 覆写基类：驱动唯一子节点并返回结果。
func tick(delta: float) -> BTNode.Status:
	var child := get_child_node()
	if child == null:
		return BTNode.Status.FAILURE
	return child._tick_tracked(delta)
