@tool
extends BTAction


##
## 追击动作。
##
## 把角色持续移向原点（演示里的"目标位置"），由上层条件决定何时结束。
##


## 移动速度（像素/秒）。
@export var speed: float = 220.0


func tick(delta: float) -> BTNode.Status:
	var actor := get_actor() as Node2D
	if actor == null:
		return BTNode.Status.FAILURE
	actor.position.x = move_toward(actor.position.x, 0.0, speed * delta)
	# 追击没有"完成"的时刻，只要条件还成立就一直是运行中。
	return BTNode.Status.RUNNING
