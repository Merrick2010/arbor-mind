@tool
@icon("uid://u1fj5ge7nbq5")
class_name BTRepeatUntil
extends BTDecorator


##
## 重复直到器。
##
## 反复执行子节点，直到表达式条件满足为止。[br]
## 子节点一旦失败就立即结束循环，避免在错误状态下空转。
##


## 终止条件表达式。[br]
## 变量 actor 与 blackboard 可直接使用，为空时视为永不满足。
@export_multiline var expression: String = "":
	set(value):
		expression = value
		_compiled = null
		_compiled_source = ""
		ArborMindStructure.refresh_warnings(self)

## 是否在条件成立时结束。[br]
## 关闭后改为条件不成立时结束，用于跑到某个标志消失为止。
@export var until_true: bool = true

## 最多执行次数，0 表示不限。[br]
## 0 表示不限制，达到次数后返回 SUCCESS。
@export var max_repeats: int = 0


## 已完成的执行次数。
var _completed: int = 0

## 已解析的表达式缓存。
var _compiled: Expression = null

## 缓存对应的源码，用于判断是否需要重新解析。
var _compiled_source: String = ""


## 在编辑器中检查配置。
func _get_configuration_warnings() -> PackedStringArray:
	var warnings := super._get_configuration_warnings()
	warnings.append_array(ArborMindStructure.check_expression_property(self))
	if expression.strip_edges().is_empty() and max_repeats == 0:
		warnings.append("既没有终止表达式也没有次数上限，会无限重复。")
	return warnings


## 覆写基类：清空执行次数。
func restart() -> void:
	_completed = 0
	super.restart()


## 覆写基类：循环执行子节点，直到达到终止条件或次数上限。
func tick(delta: float) -> BTNode.Status:
	if _is_finished():
		return BTNode.Status.SUCCESS
	var child := get_child_node()
	if child == null:
		return BTNode.Status.FAILURE
	var status := child._tick_tracked(delta)
	if status == BTNode.Status.RUNNING:
		return BTNode.Status.RUNNING
	if status == BTNode.Status.FAILURE:
		return BTNode.Status.FAILURE
	_completed += 1
	if max_repeats > 0 and _completed >= max_repeats:
		return BTNode.Status.SUCCESS
	if _is_finished():
		return BTNode.Status.SUCCESS
	# 还没到终止条件，让父节点下一帧继续驱动本节点。
	return BTNode.Status.RUNNING


## 返回是否已达到终止条件。[br]
## 表达式为空或无法解析时视为未达到，交给次数上限兜底。
func _is_finished() -> bool:
	var source := expression.strip_edges()
	if source.is_empty():
		return false
	if _compiled == null or _compiled_source != source:
		_compiled = BTNode.compile_expression(source)
		_compiled_source = source
	if _compiled == null:
		return false
	var result: Variant = evaluate_expression(_compiled)
	var truth := result is bool and bool(result)
	return truth == until_true
