@tool
@icon("uid://c2oohjknraqh7")
class_name BTUtilitySelector
extends BTNode


##
## 效用选择器。
##
## 每隔一段时间给所有 [code]BTUtility[/code] 子节点重新打分，挑分数最高的执行，其余中断。[br]
## 分数低于 min_score 的候选不参与竞争，hysteresis 与 min_dwell 用来抑制来回抖动。
##


## 重新打分的间隔，单位秒。[br]
## 0 表示每个 tick 都打分。
@export var score_interval: float = 0.15

## 参与竞争的最低分数，低于它的候选不会被选中。
@export var min_score: float = 0.05

## 新候选要高出当前候选多少分才切换。
@export var hysteresis: float = 0.1

## 选中后至少保持多久才允许切换，单位秒。
@export var min_dwell: float = 0.0


## 当前选中的子节点下标，-1 表示还没有选中。
var _chosen: int = -1

## 最近一次打分结果，与子节点顺序一一对应。
var _scores: PackedFloat32Array = PackedFloat32Array()

## 距离上一次打分过去了多久。
var _elapsed: float = 0.0

## 当前候选已经被选中的时长。
var _dwell: float = 0.0


## 在编辑器中检查子节点与打分配置。
func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	var children := get_child_nodes()
	if children.is_empty():
		warnings.append("效用选择器至少需要一个子节点。")
		return warnings
	for child in children:
		if not child is BTUtility:
			warnings.append(
				"%s 不是 BTUtility，分数固定按 0 处理，永远不会被选中。" % child.name
			)
	return warnings


## 覆写基类：中断所有子节点。
func interrupt() -> void:
	for child in get_child_nodes():
		child.interrupt()
	_chosen = -1


## 覆写基类：清空打分与选中状态。
func restart() -> void:
	_chosen = -1
	_scores.clear()
	_elapsed = 0.0
	_dwell = 0.0
	for child in get_child_nodes():
		child.restart()


## 覆写基类：按分数挑一个子节点执行。
func tick(delta: float) -> BTNode.Status:
	var children := get_child_nodes()
	if children.is_empty():
		return BTNode.Status.FAILURE
	_elapsed += delta
	_dwell += delta
	if _scores.size() != children.size() or score_interval <= 0.0 or _elapsed >= score_interval:
		_score_children(children)
		_elapsed = 0.0
	var best := _pick_best(children.size())
	if best < 0:
		if _chosen >= 0 and _chosen < children.size():
			children[_chosen].interrupt()
		_chosen = -1
		return BTNode.Status.FAILURE
	if best != _chosen:
		if _chosen >= 0 and _chosen < children.size():
			children[_chosen].interrupt()
		_chosen = best
		_dwell = 0.0
	return children[_chosen]._tick_tracked(delta)


## 返回当前选中的子节点下标。[br]
## 还没有选中时返回 -1。
func get_chosen_index() -> int:
	return _chosen


## 返回最近一次的打分结果。
func get_scores() -> PackedFloat32Array:
	return _scores


## 给所有子节点打分，非 BTUtility 记 0 分。
func _score_children(children: Array[BTNode]) -> void:
	_scores.resize(children.size())
	for index in range(children.size()):
		var child := children[index]
		if child is BTUtility:
			_scores[index] = (child as BTUtility).score()
		else:
			_scores[index] = 0.0


## 按分数、滞后与最短驻留时间挑出要执行的下标。
func _pick_best(count: int) -> int:
	var best := -1
	var best_score := min_score
	for index in range(count):
		var value := _scores[index]
		if value < min_score:
			continue
		if value > best_score:
			best_score = value
			best = index
	if best < 0:
		return -1
	if _chosen < 0 or _chosen >= count or _chosen == best:
		return best
	if _dwell < min_dwell:
		return _chosen
	# 新候选必须比当前候选高出 hysteresis 才切换。
	if best_score - _scores[_chosen] <= hysteresis:
		return _chosen
	return best
