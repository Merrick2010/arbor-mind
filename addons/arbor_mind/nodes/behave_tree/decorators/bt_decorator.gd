@icon("uid://ceikvbd3f7pk1")
@abstract
class_name BTDecorator
extends BTNode


##
## 装饰器基类。
##
## 包装唯一子节点并改变它的结果。
## 子类只需覆写 tick，中断与重置由本类统一向下传播。
##


## 在编辑器中提示子节点数量。
func _get_configuration_warnings() -> PackedStringArray:
	var warnings := super._get_configuration_warnings()
	if get_child_nodes().size() != 1:
		warnings.append("装饰器必须有且仅有一个子节点。")
	return warnings


## 覆写基类：中断唯一子节点。
func interrupt() -> void:
	var child := get_child_node()
	if child != null:
		child.interrupt()


## 覆写基类：重置唯一子节点。
func restart() -> void:
	var child := get_child_node()
	if child != null:
		child.restart()


## 返回唯一子节点；没有子节点时返回 null。
func get_child_node() -> BTNode:
	var children := get_child_nodes()
	if children.is_empty():
		return null
	return children[0]
