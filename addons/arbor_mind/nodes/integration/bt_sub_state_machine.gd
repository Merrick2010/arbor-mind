@icon("uid://cgl0i2mi5gg0b")
class_name BTSubStateMachine
extends BTNode


##
## 子状态机节点。
##
## 在行为树里跑一台状态机，用于复用已经写好的状态逻辑。
## 到达完成路径返回 SUCCESS，到达失败路径返回 FAILURE，否则持续 RUNNING。
##


## 判定为完成的路径，例如 /Patrol/Done。
@export var done_path: StringName = &""

## 判定为失败的路径，例如 /Patrol/Stuck。
@export var fail_path: StringName = &""


## 本节点驱动的子状态机。
var _machine: StateMachine = null


## 检查结构与配置问题，供编辑器在场景树里提示。
func _get_configuration_warnings() -> PackedStringArray:
	var warnings := super._get_configuration_warnings()
	if _find_machine() == null:
		warnings.append("节点下需要一个 StateMachine 子节点。")
	if done_path == &"" and fail_path == &"":
		warnings.append("完成路径与失败路径都为空，节点会一直返回运行中。")
	return warnings


func _ready() -> void:
	# 子状态机由本节点推进，关闭它自己的处理函数避免重复 tick。
	_machine = _find_machine()
	if _machine != null:
		_machine.set_process(false)
		_machine.set_physics_process(false)


## 覆写基类：中断时把状态机退回未启动状态。
func interrupt() -> void:
	if _machine != null:
		_machine.stop()


## 覆写基类：重置时同样退回初始状态，下次 tick 重新开始。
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


func _resolve_machine() -> StateMachine:
	if _machine == null:
		_machine = _find_machine()
	return _machine


func _find_machine() -> StateMachine:
	for child in get_children():
		if child is StateMachine:
			return child as StateMachine
	return null


func _is_in(machine: StateMachine, path: StringName) -> bool:
	if path == &"":
		return false
	return machine.is_in(path)
