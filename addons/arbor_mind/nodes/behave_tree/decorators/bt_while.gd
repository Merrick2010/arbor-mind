@tool
@icon("uid://ci4xwsew63x0i")
class_name BTWhile
extends BTDecorator


##
## 条件循环器。
##
## 表达式成立时每帧执行子节点：子节点成功就继续下一轮，返回 RUNNING 就等下帧。[br]
## 条件不成立时中断子节点并返回 FAILURE，可用于持续采集、持续转向这类常驻行为。
##


## 循环条件表达式。[br]
## 变量 actor 与 blackboard 可直接使用。
@export_multiline var expression: String = "":
	set(value):
		expression = value
		_compiled = null
		_compiled_source = ""
		ArborMindStructure.refresh_warnings(self)


## 已解析的表达式缓存。
var _compiled: Expression = null

## 缓存对应的源码，用于判断是否需要重新解析。
var _compiled_source: String = ""


## 在编辑器中检查配置。
func _get_configuration_warnings() -> PackedStringArray:
	var warnings := super._get_configuration_warnings()
	warnings.append_array(ArborMindStructure.check_expression_property(self))
	if expression.strip_edges().is_empty():
		warnings.append("没有条件表达式，while 永远不会执行子节点。")
	return warnings


## 覆写基类：条件成立时驱动子节点，否则中断。
func tick(delta: float) -> BTNode.Status:
	var child := get_child_node()
	if not _is_condition_true():
		if child != null:
			child.interrupt()
		return BTNode.Status.FAILURE
	if child == null:
		return BTNode.Status.FAILURE
	var status := child._tick_tracked(delta)
	if status == BTNode.Status.RUNNING:
		return BTNode.Status.RUNNING
	if status == BTNode.Status.FAILURE:
		return BTNode.Status.FAILURE
	# 子节点完成一轮，下一帧继续。
	return BTNode.Status.RUNNING


## 返回条件是否成立。
func _is_condition_true() -> bool:
	var source := expression.strip_edges()
	if source.is_empty():
		return false
	if _compiled == null or _compiled_source != source:
		_compiled = BTNode.compile_expression(source)
		_compiled_source = source
	if _compiled == null:
		return false
	var result: Variant = evaluate_expression(_compiled)
	return result is bool and bool(result)
