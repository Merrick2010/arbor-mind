@tool
@icon("uid://bvtw8762l4c0u")
class_name BTUtility
extends BTDecorator


##
## 效用候选。
##
## 给子树加一个 0 到 1 的分数，供 [code]BTUtilitySelector[/code] 比较大小。[br]
## 填表达式即可用策划配置打分，也可以继承本类覆写 [code]evaluate_score[/code] 用代码算分。
##


## 打分表达式。[br]
## 结果会被乘上 weight，非数值结果按 0 分处理。
@export_multiline var expression: String = "":
	set(value):
		expression = value
		_compiled = null
		_compiled_source = ""
		ArborMindStructure.refresh_warnings(self)

## 权重，用来放大或压低这一项的分数。
@export var weight: float = 1.0


## 已解析的表达式缓存。
var _compiled: Expression = null

## 缓存对应的源码，用于判断是否需要重新解析。
var _compiled_source: String = ""


## 在编辑器中检查打分表达式。
func _get_configuration_warnings() -> PackedStringArray:
	var warnings := super._get_configuration_warnings()
	warnings.append_array(ArborMindStructure.check_expression_property(self))
	return warnings


## 覆写基类：分数只用于比较，具体行为交给子节点。
func tick(delta: float) -> BTNode.Status:
	var child := get_child_node()
	if child == null:
		return BTNode.Status.FAILURE
	return child._tick_tracked(delta)


## 返回本候选的分数。[br]
## 填了表达式就用表达式，否则调用 evaluate_score。
func score() -> float:
	var source := expression.strip_edges()
	if source.is_empty():
		return maxf(evaluate_score(), 0.0)
	if _compiled == null or _compiled_source != source:
		_compiled = BTNode.compile_expression(source)
		_compiled_source = source
	if _compiled == null:
		return 0.0
	var result: Variant = evaluate_expression(_compiled)
	if not (result is float or result is int or result is bool):
		return 0.0
	return maxf(float(result) * weight, 0.0)


## 用代码打分时覆写本方法，返回值会被截到不小于 0。[br]
## 默认返回 0，表示这一项不参与竞争。
func evaluate_score() -> float:
	return 0.0
