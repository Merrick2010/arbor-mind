@tool
extends BTAction


##
## 巡逻动作。
##
## 在左右两个边界之间往返移动，永远返回运行中。
##


## 移动速度（像素/秒）。
@export var speed: float = 140.0

## 单侧巡逻半径（像素）。
@export var patrol_radius: float = 320.0


## 当前移动方向：1 向右，-1 向左。
var _direction: float = 1.0


func tick(delta: float) -> BTNode.Status:
	var actor := get_actor() as Node2D
	if actor == null:
		return BTNode.Status.FAILURE
	actor.position.x += _direction * speed * delta
	# 越过边界就掉头，模拟来回巡逻。
	if actor.position.x > patrol_radius:
		actor.position.x = patrol_radius
		_direction = -1.0
	elif actor.position.x < -patrol_radius:
		actor.position.x = -patrol_radius
		_direction = 1.0
	return BTNode.Status.RUNNING
