@tool
@icon("uid://dg5spmv503mms")
@abstract
class_name SMState
extends Node


##
## 状态机中的状态基类。
##
## 叶子状态继承本类。[br]
## StateMachine 也继承本类，因此状态机可以互相嵌套。
##


## 本机内的唯一标识。[br]
## 留空时取节点名。
@export var state_id: StringName = &"":
	set(value):
		state_id = value
		ArborMindStructure.refresh_warnings(self)

## 是否为所属状态机的初始状态。[br]
## 同一台状态机内至多一个。
@export var is_initial: bool = false:
	set(value):
		is_initial = value
		ArborMindStructure.refresh_warnings(self)

## 进入守卫表达式。[br]
## 变量 from、to、blackboard、payload 可直接使用，结果不是布尔时按拒绝处理。[br]
## 留空表示不设守卫，也可以覆写 can_enter 用代码判断。
@export_multiline var guard_expression: String = "":
	set(value):
		guard_expression = value
		_guard = null
		_guard_source = ""
		ArborMindStructure.refresh_warnings(self)


## 所属状态机，由父级在收集子状态时写入。[br]
## 根状态机为 null。
var _machine: StateMachine = null

## 黑板引用，由根状态机下发。
var _blackboard: Blackboard = null

## 已编译的守卫表达式。
var _guard: Expression = null

## 守卫表达式对应的源码，用于判断是否需要重新解析。
var _guard_source: String = ""


## 返回本机内使用的标识。
func get_state_id() -> StringName:
	if state_id != &"":
		return state_id
	return StringName(name)


## 返回所属状态机。[br]
## 根状态机返回 null。
func get_machine() -> StateMachine:
	return _machine


## 返回从根状态机到本状态的逻辑路径，例如 /Player/Locomotion/Idle。
func get_state_path() -> String:
	# 沿 _machine 链向上收集，根状态的 _machine 为 null，循环自然终止。
	var segments: PackedStringArray = []
	var cursor: SMState = self
	while cursor != null:
		segments.append(String(cursor.get_state_id()))
		cursor = cursor.get_machine()
	segments.reverse()
	return "/" + "/".join(segments)


## 返回黑板。[br]
## 未下发时为 null。
func get_blackboard() -> Blackboard:
	return _blackboard


## 请求切换状态。[br]
## 请求只入队，由根状态机在本次 [code]tick[/code] 末尾统一执行。
func request_transition(target: StringName, payload: Variant = null) -> void:
	if _machine == null:
		push_error("SMState: 状态 %s 不属于任何状态机，无法转移" % get_state_path())
		return
	_machine.request_transition(target, payload)


## 返回是否允许从 from 进入本状态。[br]
## 守卫表达式不通过时返回 false，转移会被拒绝并上报原因。
func can_enter(from: SMState, payload: Variant) -> bool:
	var source := guard_expression.strip_edges()
	if source.is_empty():
		return true
	if _guard == null or _guard_source != source:
		_guard = _compile_guard(source)
		_guard_source = source
	if _guard == null:
		return false
	var result: Variant = _guard.execute([from, self, get_blackboard(), payload])
	return result is bool and bool(result)


## 进入本状态时调用。[br]
## from 为同层的上一个状态，首次进入时为 null。
func enter(_from: SMState, _payload: Variant) -> void:
	pass


## 退出本状态时调用。[br]
## to 为同层的下一个状态，整体退出时为 null。
func exit(_to: SMState, _reason: StringName) -> void:
	pass


## 每逻辑帧调用一次，参数为帧间隔秒数。[br]
## 链式 [code]tick[/code] 时父状态先于子状态。
func tick(_delta: float) -> void:
	pass


## 每物理帧调用一次，参数为帧间隔秒数。[br]
## 链式 [code]tick[/code] 时父状态先于子状态。
func physics_tick(_delta: float) -> void:
	pass


## 处理事件。[br]
## 消费了事件返回 [code]true[/code]，未消费返回 [code]false[/code] 并继续向父状态冒泡。
func handle_event(_event: StringName, _payload: Variant) -> bool:
	return false


## 编译守卫表达式，变量表固定为 from、to、blackboard、payload。[br]
## 语法错误时返回 null，调用方按不通过处理。
static func _compile_guard(source: String) -> Expression:
	var compiled := Expression.new()
	var variables := PackedStringArray(["from", "to", "blackboard", "payload"])
	if compiled.parse(source.strip_edges(), variables) != OK:
		return null
	return compiled


##
## 进入场景树时挂上结构监听。
##
## 编辑器里子节点的增减会让父节点的警告变化，需要在变化后主动重算。
func _enter_tree() -> void:
	if not Engine.is_editor_hint():
		return
	if not child_entered_tree.is_connected(_on_child_changed):
		child_entered_tree.connect(_on_child_changed)
		child_exiting_tree.connect(_on_child_changed)
		renamed.connect(_on_renamed)
	ArborMindStructure.refresh_warnings(self)


## 检查结构与配置问题，供编辑器在场景树与结构视图里提示。
func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	var source := guard_expression.strip_edges()
	if not source.is_empty() and _compile_guard(source) == null:
		warnings.append("守卫表达式无法解析：%s" % source)
	return warnings


## 子节点增减或移出场景树后重算本节点的警告。
func _on_child_changed(_node: Node) -> void:
	ArborMindStructure.refresh_warnings(self)


## 重命名后重算本节点的警告，因为标识会回退到节点名。
func _on_renamed() -> void:
	ArborMindStructure.refresh_warnings(self)
