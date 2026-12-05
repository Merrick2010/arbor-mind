@tool
class_name DemoState
extends SMState


##
## 演示用状态。
##
## 打印进入/退出日志，并可在一段时间后自动转移。
##


## 进入后停留多久自动转移。[br]
## 小于等于 0 时不自动转移。
@export var auto_exit_after: float = 0.0

## 自动转移的目标。[br]
## 写 &"^" 表示把控制权交还父状态机。
@export var auto_exit_target: StringName = &""


## 已停留的时间。
var _elapsed: float = 0.0


func enter(from: SMState, _payload: Variant) -> void:
	_elapsed = 0.0
	print("[enter] %s  (from %s)" % [get_state_path(), _describe(from)])


func exit(to: SMState, _reason: StringName) -> void:
	print("[exit ] %s  -> %s" % [get_state_path(), _describe(to)])


func tick(delta: float) -> void:
	if auto_exit_after <= 0.0 or auto_exit_target == &"":
		return
	_elapsed += delta
	# 到点后交还控制权，具体切到哪个状态由目标路径决定。
	if _elapsed >= auto_exit_after:
		_elapsed = 0.0
		request_transition(auto_exit_target)


func _describe(state: SMState) -> String:
	if state == null:
		return "null"
	return String(state.get_state_id())
