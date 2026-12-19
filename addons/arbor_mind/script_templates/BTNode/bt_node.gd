@tool
extends BTNode


##
## 自定义行为树节点。
##
## 继承本类时至少覆写 [method tick]。[br]
## [method before_run] 与 [method after_run] 每次 tick 成对调用。[br]
## [method interrupt] 与 [method restart] 负责清理运行状态。
##


## 覆写基类：执行一次 tick 并返回状态码。
func tick(_delta: float) -> BTNode.Status:
	return BTNode.Status.FAILURE


## 覆写基类：每次 tick 前调用，用于一次性准备。
func before_run() -> void:
	pass


## 覆写基类：每次 tick 结束后调用，与 before_run 成对。
func after_run() -> void:
	pass


## 覆写基类：中断本节点，释放运行中的资源。
func interrupt() -> void:
	pass


## 覆写基类：清空内部记忆，让下一次 tick 从头开始。
func restart() -> void:
	pass
