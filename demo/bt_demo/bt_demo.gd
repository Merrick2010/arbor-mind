extends Node2D


##
## 行为树演示。
##
## 周期性切换"是否发现目标"，让选择节点在追击与巡逻之间来回切换。[br]
## 无头查看：godot --headless --path . --fixed-fps 60 --quit-after 400 res://demo/bt_demo/bt_demo.tscn
##


## 每隔多少秒切换一次"是否有目标"。
@export var toggle_interval: float = 2.0


## 行为树节点。
var _tree: BehaviorTree

## 被行为树驱动的角色。
var _actor: Node2D

## 界面标签。
var _label: Label = null

## 当前是否发现目标。
var _has_target: bool = false

## 距下次切换的累计时间。
var _elapsed: float = 0.0

## 上一次看到的状态码，用于只在变化时打印。
var _last_status: int = BTNode.Status.FAILURE

## 上一次看到的运行节点名，用于在分支切换时打印。
var _last_running: String = "-"


func _ready() -> void:
	_tree = $Tree as BehaviorTree
	_actor = $Actor as Node2D
	_label = $HUD as Label
	if _tree == null:
		push_error("行为树演示缺少 BehaviorTree 节点。")
		return
	_tree.get_blackboard().set_value("has_target", _has_target)
	print("[就绪] 行为树已启动，actor = %s" % _actor.name)


func _process(delta: float) -> void:
	if _tree == null:
		return
	_elapsed += delta
	if _elapsed >= toggle_interval:
		_elapsed -= toggle_interval
		_toggle_target()
	var status := _tree.get_last_status()
	var running := _tree.find_running_node()
	var running_name := "-" if running == null else String(running.name)
	# 状态码或运行分支发生变化时才输出，避免每帧刷屏。
	if status != _last_status or running_name != _last_running:
		_last_status = status
		_last_running = running_name
		_report(status, running_name)


func _toggle_target() -> void:
	_has_target = not _has_target
	_tree.get_blackboard().set_value("has_target", _has_target)
	print("[切换] 发现目标 = %s" % _has_target)


func _report(status: int, running_name: String) -> void:
	print("[行为] 状态=%s 运行节点=%s 角色X=%.1f" % [_status_name(status), running_name, _actor.position.x])
	if _label != null:
		_label.text = "状态：%s\n运行节点：%s\n发现目标：%s" % [
			_status_name(status),
			running_name,
			_has_target,
		]


func _status_name(status: int) -> String:
	match status:
		BTNode.Status.SUCCESS:
			return "成功"
		BTNode.Status.FAILURE:
			return "失败"
		_:
			return "运行中"
