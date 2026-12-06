@tool
@icon("uid://cgl0i2mi5gg0b")
class_name BTSubStateMachine
extends BTNode


##
## 子状态机节点。
##
## 在行为树里跑一台状态机，用于复用已经写好的状态逻辑。[br]
## 到达完成路径返回 [code]SUCCESS[/code]，到达失败路径返回 [code]FAILURE[/code]，否则持续 [code]RUNNING[/code]。
##


## 判定为完成的路径，例如 /Patrol/Done。
@export var done_path: StringName = &"":
	set(value):
		done_path = value
		ArborMindStructure.refresh_warnings(self)

## 判定为失败的路径，例如 /Patrol/Stuck。
@export var fail_path: StringName = &"":
	set(value):
		fail_path = value
		ArborMindStructure.refresh_warnings(self)


## 本节点驱动的子状态机。
var _machine: StateMachine = null


## 检查结构与配置问题，供编辑器在场景树里提示。
func _get_configuration_warnings() -> PackedStringArray:
	return ArborMindStructure.check_bt_sub_state_machine(self)


func _ready() -> void:
	# 编辑器里只读结构即可，不接管子状态机，避免编辑场景时跑逻辑。
	if Engine.is_editor_hint():
		return
	# 子状态机由本节点推进，关闭它自己的处理函数避免重复 tick。
	_machine = _find_machine()
	if _machine != null:
		_machine.set_process(false)
		_machine.set_physics_process(false)


## 覆写基类：中断时把状态机退回未启动状态。
func interrupt() -> void:
	if _machine != null:
		_machine.stop()


## 覆写基类：重置时同样退回初始状态，下次 [code]tick[/code] 重新开始。
func restart() -> void:
	if _machine != null:
		_machine.stop()


## 覆写基类：推进子状态机并给出状态码。
func tick(delta: float) -> BTNode.Status:
	var machine := _resolve_machine()
	if machine == null:
		return BTNode.Status.FAILURE
	if machine.get_active_state() == null:
		machine.start()
	machine.advance(delta)
	if _is_in(machine, done_path):
		return BTNode.Status.SUCCESS
	if _is_in(machine, fail_path):
		return BTNode.Status.FAILURE
	return BTNode.Status.RUNNING


## 取缓存的子状态机，缓存失效时重新查找。
func _resolve_machine() -> StateMachine:
	if _machine == null:
		_machine = _find_machine()
	return _machine


## 取第一个子状态机。
func _find_machine() -> StateMachine:
	for child in get_children():
		if child is StateMachine:
			return child as StateMachine
	return null


## 判断子状态机的激活链是否落在给定路径之下。
func _is_in(machine: StateMachine, path: StringName) -> bool:
	if path == &"":
		return false
	return machine.is_in(path)
