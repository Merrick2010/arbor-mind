@tool
extends SMState


##
## 自定义状态。
##
## 状态机在进入与退出时调用对应方法。[br]
## 每逻辑帧在 [method tick] 里写逻辑，用 [method request_transition] 请求切换。
##


## 覆写基类：进入本状态时调用。[br]
## 传入的 from 为同层的上一个状态，首次进入时为 null。
func enter(_from: SMState, _payload: Variant) -> void:
	pass


## 覆写基类：退出本状态时调用。[br]
## 传入的 to 为同层的下一个状态，整体退出时为 null。
func exit(_to: SMState, _reason: StringName) -> void:
	pass


## 覆写基类：每逻辑帧调用一次。[br]
## delta 为帧间隔秒数，链式 tick 时父状态先于子状态。
func tick(_delta: float) -> void:
	pass


## 覆写基类：处理事件并返回是否已消费。[br]
## 未消费的事件会继续向父状态冒泡。
func handle_event(_event: StringName, _payload: Variant) -> bool:
	return false
