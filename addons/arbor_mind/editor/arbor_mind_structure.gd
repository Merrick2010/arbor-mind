@tool
class_name ArborMindStructure
extends RefCounted


##
## 状态机与行为树的结构读取与配置检查。
##
## 只读取节点属性与子节点，不调用实例方法。[br]
## 编辑器里的脚本实例是占位实现，方法调用不可用，属性读取可用，[br]
## 因此结构视图与配置警告都走这里，运行时与编辑器行为一致。
##


## 行类别：状态机。
const KIND_MACHINE := "machine"

## 行类别：状态。
const KIND_STATE := "state"

## 行类别：行为树。
const KIND_BEHAVIOR := "behavior"

## 行类别：行为树节点。
const KIND_NODE := "node"

## 各类节点对应的图标 uid。[br]
## 图标资源在 addons/arbor_mind/icons 下。
const ICONS := {
	"StateMachine": "uid://d1xnu4l7ukbfu",
	"SMState": "uid://dg5spmv503mms",
	"BTState": "uid://msj4uqfl8scg",
	"BTSubStateMachine": "uid://cgl0i2mi5gg0b",
	"BehaviorTree": "uid://bno11nuxes0dj",
	"BTNode": "uid://duhlnp07isx55",
	"BTComposite": "uid://8rt725aock7a",
	"BTSequence": "uid://b68dt1f7flm4a",
	"BTSelector": "uid://b5yf2f1nvyhy1",
	"BTParallel": "uid://cq5o35ody6sv0",
	"BTDecorator": "uid://ceikvbd3f7pk1",
	"BTInverter": "uid://ny76t86ta0n4",
	"BTFailer": "uid://butefabyckp1p",
	"BTRepeater": "uid://cyallwnxhev3a",
	"BTRetry": "uid://dqj4mt642rkar",
	"BTCooldown": "uid://c6v022qytppy4",
	"BTAction": "uid://dihv02evvesxv",
	"BTCondition": "uid://73rddsuhbejn",
	"Blackboard": "uid://isy8bsvouexu",
}


## 图标缓存，键是图标 uid。
static var _icon_cache: Dictionary[String, Texture2D] = {}


## 构建结构行。[br]
## 目标不是状态机或行为树时返回空数组。
static func build_rows(target: Node) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if target == null:
		return rows
	if target is StateMachine:
		_append_machine(rows, target as StateMachine, 0, "")
	elif target is BehaviorTree:
		_append_behavior(rows, target as BehaviorTree, 0)
	return rows


##
## 让指定节点及其上级重新计算配置警告。
##
## 编辑器只在结构或属性变化时重算，改完配置后黄三角不会自己消失，需要主动通知。[br]
## 向上只走到本插件自己的节点，避免波及无关节点。
static func refresh_warnings(node: Node) -> void:
	if node == null or not Engine.is_editor_hint():
		return
	if not node.is_inside_tree():
		return
	var cursor: Node = node
	while cursor != null:
		if not (cursor is SMState or cursor is BTNode or cursor is BehaviorTree):
			break
		cursor.update_configuration_warnings()
		cursor = cursor.get_parent()


## 按节点类型收集配置问题。[br]
## 没有问题时返回空数组。
static func check_node(node: Node) -> PackedStringArray:
	if node is StateMachine:
		return check_state_machine(node as StateMachine)
	if node is BTState:
		return check_bt_state(node as BTState)
	if node is BTSubStateMachine:
		return check_bt_sub_state_machine(node as BTSubStateMachine)
	if node is BehaviorTree:
		return check_behavior_tree(node as BehaviorTree)
	if node is BTDecorator:
		return check_decorator(node as BTDecorator)
	if node is BTParallel:
		return check_parallel(node as BTParallel)
	if node is BTCondition:
		return check_condition(node as BTCondition)
	if node is BTComposite:
		return check_composite(node as BTComposite)
	return PackedStringArray()


## 检查状态机：空机、初始状态数量、标识重复与嵌套机自启动。
static func check_state_machine(machine: StateMachine) -> PackedStringArray:
	var warnings := PackedStringArray()
	var states := _state_children(machine)
	if states.is_empty():
		warnings.append("状态机至少需要一个直接子状态。")
		return warnings
	var is_parallel := _flag(machine, "parallel")
	var initial_count := 0
	var seen: Dictionary[StringName, bool] = {}
	for state in states:
		var id := _state_id(state)
		if seen.has(id):
			warnings.append("状态标识重复：%s，转移只会命中先找到的那个。" % id)
		else:
			seen[id] = true
		if _flag(state, "is_initial"):
			initial_count += 1
		if is_parallel and state is StateMachine and _flag(state, "history_mode"):
			warnings.append("并行区域 %s 的 history_mode 不会生效，并行机不记忆历史。" % id)
		warnings.append_array(check_guard(state))
		if state is StateMachine and _flag(state, "auto_start"):
			warnings.append("嵌套状态机 %s 不需要 auto_start，tick 由根状态机驱动。" % id)
	var board: Variant = machine.get("blackboard")
	if board is Blackboard:
		warnings.append_array(check_blackboard(board as Blackboard))
	# 并行机所有子状态同时激活，is_initial 不参与启动。
	if not is_parallel:
		if initial_count == 0:
			warnings.append("没有标记 is_initial 的子状态，start() 无法启动。")
		elif initial_count > 1:
			warnings.append("有 %d 个 is_initial 的子状态，只会使用第一个。" % initial_count)
	elif _flag(machine, "history_mode"):
		warnings.append("并行机会忽略 history_mode，各区域重新进入时都回到 is_initial。")
	return warnings


## 检查行为树的根节点数量。
static func check_behavior_tree(tree: BehaviorTree) -> PackedStringArray:
	var warnings := PackedStringArray()
	var roots := _bt_children(tree).size()
	if roots == 0:
		warnings.append("行为树需要一个根节点。")
	elif roots > 1:
		warnings.append("行为树只能有一个根节点，多余节点会被忽略。")
	var board: Variant = tree.get("blackboard")
	if board is Blackboard:
		warnings.append_array(check_blackboard(board as Blackboard))
	return warnings


## 检查组合节点是否至少有一个子节点。
static func check_composite(composite: BTComposite) -> PackedStringArray:
	var warnings := PackedStringArray()
	if _bt_children(composite).is_empty():
		warnings.append("组合节点至少需要一个子节点。")
	return warnings


## 检查并行节点是否至少有一个子节点。
static func check_parallel(parallel: BTParallel) -> PackedStringArray:
	var warnings := PackedStringArray()
	if _bt_children(parallel).is_empty():
		warnings.append("并行节点至少需要一个子节点。")
	return warnings


## 检查装饰器是否恰好有一个子节点。
static func check_decorator(decorator: BTDecorator) -> PackedStringArray:
	var warnings := PackedStringArray()
	if _bt_children(decorator).size() != 1:
		warnings.append("装饰器必须有且仅有一个子节点。")
	return warnings


## 检查条件表达式是否可解析。
## 检查黑板声明表与现有数据是否一致。
static func check_blackboard(board: Blackboard) -> PackedStringArray:
	if board == null:
		return PackedStringArray()
	return board.validate()


## 检查状态上配置的进入守卫表达式能否解析。
static func check_guard(state: SMState) -> PackedStringArray:
	var warnings := PackedStringArray()
	var source := _text(state, "guard_expression").strip_edges()
	if source.is_empty():
		return warnings
	if not _parse_expression(source, PackedStringArray(["from", "to", "blackboard", "payload"])):
		warnings.append("守卫表达式无法解析：%s" % source)
	return warnings


## 检查条件节点的表达式能否解析。
static func check_condition(condition: BTCondition) -> PackedStringArray:
	return check_expression_property(condition)


## 检查任意节点上名为 expression 的属性能否解析。[br]
## 条件叶子与带表达式的装饰器共用这段判断。
static func check_expression_property(node: Node) -> PackedStringArray:
	var warnings := PackedStringArray()
	var source := _text(node, "expression").strip_edges()
	if source.is_empty():
		return warnings
	if not _parse_expression(source):
		warnings.append("条件表达式无法解析：%s" % source)
	return warnings


## 检查行为树状态是否挂了行为树、是否配置了转移目标。
static func check_bt_state(state: BTState) -> PackedStringArray:
	var warnings := PackedStringArray()
	if _behavior_children(state).is_empty():
		warnings.append("状态下需要一个 BehaviorTree 子节点。")
	if _state_name(state, "success_target") == &"" and _state_name(state, "failure_target") == &"":
		warnings.append("成功与失败目标都为空，行为树跑完后状态不会切换。")
	return warnings


## 检查子状态机节点是否挂了状态机、是否配置了判定路径。
static func check_bt_sub_state_machine(node: BTSubStateMachine) -> PackedStringArray:
	var warnings := PackedStringArray()
	if _machine_children(node).is_empty():
		warnings.append("节点下需要一个 StateMachine 子节点。")
	if _state_name(node, "done_path") == &"" and _state_name(node, "fail_path") == &"":
		warnings.append("完成路径与失败路径都为空，节点会一直返回运行中。")
	return warnings


## 把状态码翻成中文名称。[br]
## -1 视为尚未执行。
static func status_name(status: int) -> String:
	match status:
		BTNode.Status.SUCCESS:
			return "成功"
		BTNode.Status.FAILURE:
			return "失败"
		BTNode.Status.RUNNING:
			return "运行中"
	return "未执行"


## 返回节点对应的图标。[br]
## 脚本没有登记图标时沿继承链向上找，找不到返回 null。
static func icon_for(node: Node) -> Texture2D:
	if node == null:
		return null
	var script: Script = node.get_script() as Script
	while script != null:
		var name := String(script.get_global_name())
		if ICONS.has(name):
			return _load_icon(ICONS[name])
		script = script.get_base_script()
	return null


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


## 关闭一棵 [Tree] 里所有单元格的自动翻译。[br]
## 节点名与状态标识都是用户数据，撞上翻译表里的词会被改写（例如 Idle 变成“空闲”）。[br]
## 树重建之后调用一次即可。
static func disable_tree_translation(tree: Tree) -> void:
	if tree == null:
		return
	_disable_item_translation(tree.get_root(), tree.columns)


## 递归关闭某一行的自动翻译，避免用户数据被当成界面文案。
static func _disable_item_translation(item: TreeItem, columns: int) -> void:
	if item == null:
		return
	for column in columns:
		item.set_auto_translate_mode(column, Node.AUTO_TRANSLATE_MODE_DISABLED)
	_disable_item_translation(item.get_first_child(), columns)
	_disable_item_translation(item.get_next(), columns)


## 把一台状态机及其子状态追加成结构行。
static func _append_machine(
	rows: Array[Dictionary], machine: StateMachine, depth: int, prefix: String
) -> void:
	var id := String(_state_id(machine))
	var path := "%s/%s" % [prefix, id]
	var marks := PackedStringArray()
	# 编辑器里子状态尚未收集，层级以深度为准：最顶层是根机，其余都是嵌套机。
	marks.append("根" if depth == 0 else "机")
	# 激活链只在运行时可靠；编辑器里的实例没有方法调用能力。
	if not Engine.is_editor_hint():
		var active := machine.get_active_state()
		if active != null:
			marks.append("激活 " + String(_state_id(active)))
	var row := _make_row(machine, depth, id, KIND_MACHINE, "状态机", marks, path)
	rows.append(row)
	for state in _state_children(machine):
		if state is StateMachine:
			_append_machine(rows, state as StateMachine, depth + 1, path)
			continue
		var state_id := String(_state_id(state))
		var state_marks := _state_marks(state)
		var detail := type_name(state)
		var state_path := "%s/%s" % [path, state_id]
		rows.append(
			_make_row(state, depth + 1, state_id, KIND_STATE, detail, state_marks, state_path)
		)


## 把一棵行为树追加成结构行。
static func _append_behavior(rows: Array[Dictionary], tree: BehaviorTree, depth: int) -> void:
	var marks := _behavior_marks(tree)
	rows.append(_make_row(tree, depth, String(tree.name), KIND_BEHAVIOR, "行为树", marks, ""))
	for child in _bt_children(tree):
		_append_node(rows, child, depth + 1)


## 把一个行为树节点及其子树追加成结构行。
static func _append_node(rows: Array[Dictionary], node: BTNode, depth: int) -> void:
	var marks := _node_marks(node)
	rows.append(_make_row(node, depth, String(node.name), KIND_NODE, type_name(node), marks, ""))
	for child in _bt_children(node):
		_append_node(rows, child, depth + 1)


## 收集状态行的标记，比如「激活」与「初始」。
static func _state_marks(state: SMState) -> PackedStringArray:
	var marks := PackedStringArray()
	if _flag(state, "is_initial"):
		marks.append("初始")
	if state is StateMachine:
		marks.append("机")
	if state is BTState:
		var success := _state_name(state, "success_target")
		var failure := _state_name(state, "failure_target")
		if success != &"":
			marks.append("成功→" + String(success))
		if failure != &"":
			marks.append("失败→" + String(failure))
	return marks


## 收集行为树根的标记，比如「运行中」。
static func _behavior_marks(tree: BehaviorTree) -> PackedStringArray:
	var marks := PackedStringArray()
	if not _flag(tree, "enabled"):
		marks.append("已停用")
	if not Engine.is_editor_hint():
		marks.append("上次 " + status_name(int(tree.get_last_status())))
	return marks


## 收集行为树节点的标记，比如状态码与运行标记。
static func _node_marks(node: BTNode) -> PackedStringArray:
	var marks := PackedStringArray()
	if not Engine.is_editor_hint():
		var status := node.get_debug_status()
		if status >= 0:
			marks.append(status_name(status))
	if node is BTCondition:
		var source := _text(node, "expression").strip_edges()
		marks.append("表达式" if not source.is_empty() else "覆写 check()")
	if node is BTSubStateMachine:
		var done := _state_name(node, "done_path")
		var fail := _state_name(node, "fail_path")
		if done != &"":
			marks.append("完成→" + String(done))
		if fail != &"":
			marks.append("失败→" + String(fail))
	return marks


## 组装一行结构数据。
static func _make_row(
	node: Node,
	depth: int,
	label: String,
	kind: String,
	detail: String,
	marks: PackedStringArray,
	path: String
) -> Dictionary[String, Variant]:
	return {
		"node": node,
		"depth": depth,
		"label": label,
		"kind": kind,
		"detail": detail,
		"marks": marks,
		"path": path,
		"warning": not check_node(node).is_empty(),
	}


## 取状态机的直接子状态。
static func _state_children(machine: Node) -> Array[SMState]:
	var states: Array[SMState] = []
	for child in machine.get_children():
		if child is SMState:
			states.append(child as SMState)
	return states


## 取行为树里的直接子行为树节点。
static func _bt_children(node: Node) -> Array[BTNode]:
	var nodes: Array[BTNode] = []
	for child in node.get_children():
		if child is BTNode:
			nodes.append(child as BTNode)
	return nodes


## 取行为树节点的直接子节点。
static func _behavior_children(node: Node) -> Array[Node]:
	var nodes: Array[Node] = []
	for child in node.get_children():
		if child is BehaviorTree:
			nodes.append(child)
	return nodes


## 取状态机的直接子节点。
static func _machine_children(node: Node) -> Array[Node]:
	var nodes: Array[Node] = []
	for child in node.get_children():
		if child is StateMachine:
			nodes.append(child)
	return nodes


## 取状态标识，留空时退回节点名。
static func _state_id(state: Node) -> StringName:
	var id := _state_name(state, "state_id")
	if id != &"":
		return id
	return StringName(state.name)


## 按属性名读取 StringName 值。
static func _state_name(node: Node, property: String) -> StringName:
	var value: Variant = node.get(property)
	if value == null:
		return &""
	return StringName(value)


## 按属性名读取 bool 值。
static func _flag(node: Node, property: String) -> bool:
	var value: Variant = node.get(property)
	if value is bool:
		return value
	return false


## 按属性名读取 String 值。
static func _text(node: Node, property: String) -> String:
	var value: Variant = node.get(property)
	if value is String:
		return value
	return ""


## 按 uid 加载图标并缓存。
static func _load_icon(uid: String) -> Texture2D:
	if _icon_cache.has(uid):
		var cached: Texture2D = _icon_cache[uid]
		# 图标重新导入后旧纹理可能已释放，缓存要跟着失效。
		if is_instance_valid(cached):
			return cached
		_icon_cache.erase(uid)
	var texture := ResourceLoader.load(uid) as Texture2D
	if texture != null:
		_icon_cache[uid] = texture
	return texture


## 编译表达式，返回是否解析成功。
static func _parse_expression(
		source: String, variables: PackedStringArray = PackedStringArray()
) -> bool:
	if variables.is_empty():
		variables = PackedStringArray(["actor", "blackboard"])
	var compiled := Expression.new()
	return compiled.parse(source, variables) == OK
