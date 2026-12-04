@tool
class_name ArborMindStructure
extends RefCounted


##
## 检查器结构视图的数据构建器。
##
## 把状态机或行为树整理成扁平的树形行数据，供结构视图渲染。
## 不依赖编辑器接口，因此可以在无头环境里直接测试。
##


## 行类别：状态机。
const KIND_MACHINE := "machine"

## 行类别：状态。
const KIND_STATE := "state"

## 行类别：行为树。
const KIND_BEHAVIOR := "behavior"

## 行类别：行为树节点。
const KIND_NODE := "node"


## 构建结构行；目标不是状态机或行为树时返回空数组。
static func build_rows(target: Node) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if target == null:
		return rows
	if target is StateMachine:
		_append_machine(rows, target as StateMachine, 0, "")
	elif target is BehaviorTree:
		_append_behavior(rows, target as BehaviorTree, 0)
	return rows


## 收集目标自身的配置问题；没有问题时返回空数组。
static func collect_warnings(target: Node) -> PackedStringArray:
	var warnings := PackedStringArray()
	if target == null:
		return warnings
	if not target.has_method("_get_configuration_warnings"):
		return warnings
	var result: Variant = target.call("_get_configuration_warnings")
	if result is PackedStringArray:
		warnings.append_array(result)
	return warnings


## 返回状态码的中文名称；-1 视为尚未执行。
static func status_name(status: int) -> String:
	match status:
		BTNode.Status.SUCCESS:
			return "成功"
		BTNode.Status.FAILURE:
			return "失败"
		BTNode.Status.RUNNING:
			return "运行中"
	return "未执行"


## 返回节点显示用的类型名：优先脚本的全局类名，其次脚本文件名，最后引擎类名。
static func type_name(object: Object) -> String:
	if object == null:
		return ""
	var script := object.get_script()
	if script is Script:
		var global_name := String((script as Script).get_global_name())
		if not global_name.is_empty():
			return global_name
		var path := (script as Script).resource_path
		if not path.is_empty():
			return path.get_file().get_basename()
	return object.get_class()


static func _append_machine(
	rows: Array[Dictionary], machine: StateMachine, depth: int, prefix: String
) -> void:
	var path := "%s/%s" % [prefix, String(machine.get_state_id())]
	var marks := PackedStringArray()
	# 编辑器里子状态尚未收集，层级以深度为准：最顶层是根机，其余都是嵌套机。
	marks.append("根" if depth == 0 else "机")
	var active := machine.get_active_state()
	if active != null:
		marks.append("激活 " + String(active.get_state_id()))
	rows.append(
		_make_row(machine, depth, String(machine.get_state_id()), KIND_MACHINE, "状态机", marks, path)
	)
	for state in _child_states(machine):
		if state is StateMachine:
			_append_machine(rows, state as StateMachine, depth + 1, path)
			continue
		var state_id := String(state.get_state_id())
		var state_path := "%s/%s" % [path, state_id]
		var state_marks := _state_marks(state, active)
		var detail := type_name(state)
		rows.append(
			_make_row(state, depth + 1, state_id, KIND_STATE, detail, state_marks, state_path)
		)


static func _append_behavior(rows: Array[Dictionary], tree: BehaviorTree, depth: int) -> void:
	var marks := _behavior_marks(tree)
	rows.append(_make_row(tree, depth, String(tree.name), KIND_BEHAVIOR, "行为树", marks, ""))
	for child in tree.get_children():
		if child is BTNode:
			_append_node(rows, child as BTNode, depth + 1)


static func _append_node(rows: Array[Dictionary], node: BTNode, depth: int) -> void:
	var marks := _node_marks(node)
	rows.append(_make_row(node, depth, String(node.name), KIND_NODE, type_name(node), marks, ""))
	for child in node.get_child_nodes():
		_append_node(rows, child, depth + 1)


static func _child_states(machine: StateMachine) -> Array[SMState]:
	var states: Array[SMState] = []
	for child in machine.get_children():
		if child is SMState:
			states.append(child as SMState)
	return states


static func _state_marks(state: SMState, active: SMState) -> PackedStringArray:
	var marks := PackedStringArray()
	if state.is_initial:
		marks.append("初始")
	if state is StateMachine:
		marks.append("机")
	if state is BTState:
		var bt_state := state as BTState
		if bt_state.success_target != &"":
			marks.append("成功→" + String(bt_state.success_target))
		if bt_state.failure_target != &"":
			marks.append("失败→" + String(bt_state.failure_target))
	if active != null and active == state:
		marks.append("激活")
	return marks


static func _behavior_marks(tree: BehaviorTree) -> PackedStringArray:
	var marks := PackedStringArray()
	marks.append("上次 " + status_name(int(tree.get_last_status())))
	if not tree.enabled:
		marks.append("已停用")
	return marks


static func _node_marks(node: BTNode) -> PackedStringArray:
	var marks := PackedStringArray()
	var status := node.get_debug_status()
	if status >= 0:
		marks.append(status_name(status))
	if node is BTCondition:
		var condition := node as BTCondition
		if condition.expression.strip_edges().is_empty():
			marks.append("覆写 check()")
		else:
			marks.append("表达式")
	if node is BTSubStateMachine:
		var sub := node as BTSubStateMachine
		if sub.done_path != &"":
			marks.append("完成→" + String(sub.done_path))
		if sub.fail_path != &"":
			marks.append("失败→" + String(sub.fail_path))
	return marks


static func _make_row(
	node: Node,
	depth: int,
	label: String,
	kind: String,
	detail: String,
	marks: PackedStringArray,
	path: String
) -> Dictionary:
	var warning := false
	if node != null and node.has_method("_get_configuration_warnings"):
		var result: Variant = node.call("_get_configuration_warnings")
		warning = result is PackedStringArray and not (result as PackedStringArray).is_empty()
	return {
		"node": node,
		"depth": depth,
		"label": label,
		"kind": kind,
		"detail": detail,
		"marks": marks,
		"path": path,
		"warning": warning,
	}
