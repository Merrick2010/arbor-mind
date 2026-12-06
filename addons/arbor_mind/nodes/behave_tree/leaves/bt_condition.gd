@tool
@icon("uid://73rddsuhbejn")
class_name BTCondition
extends BTNode


##
## 条件叶子。
##
## 只做判断、不改变世界：条件成立返回 [code]SUCCESS[/code]，否则返回 [code]FAILURE[/code]。[br]
## 两种写法二选一：填写 [code]expression[/code] 用字符串表达式，或覆写 check 用代码判断。
##


## 条件表达式。[br]
## 为空时改走 check，可直接使用变量 actor 与 blackboard。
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


## 在编辑器中检查表达式语法。
func _get_configuration_warnings() -> PackedStringArray:
	return ArborMindStructure.check_condition(self)


## 覆写基类：执行条件判断。
func tick(_delta: float) -> BTNode.Status:
	if evaluate():
		return BTNode.Status.SUCCESS
	return BTNode.Status.FAILURE


## 返回条件是否成立。[br]
## 填了表达式就用表达式，否则调用 check。
func evaluate() -> bool:
	var source := expression.strip_edges()
	if source.is_empty():
		return check()
	if _compiled == null or _compiled_source != source:
		_compiled = _parse(source)
		_compiled_source = source
	if _compiled == null:
		return false
	var result: Variant = _compiled.execute([get_actor(), get_blackboard()])
	if result is bool:
		return result
	return false


## 用代码判断条件。[br]
## 不填表达式时由子类覆写本方法。
func check() -> bool:
	return true


## 编译表达式，失败时返回 null。
func _parse(source: String) -> Expression:
	var compiled := Expression.new()
	if compiled.parse(source, PackedStringArray(["actor", "blackboard"])) != OK:
		return null
	return compiled
