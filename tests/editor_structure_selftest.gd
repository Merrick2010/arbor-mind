extends SceneTree


##
## 检查器结构视图与配置警告的无头自检。
##
## 直接构造状态机与行为树，断言结构行、标记与警告文本，[br]
## 并对视图做一次最小化的实例化检查。
##


## 结构视图脚本。
const ArborMindStructureView := preload(
	"res://addons/arbor_mind/editor/arbor_mind_structure_view.gd"
)


var _passed := 0

var _failed := 0

var _selected: Node = null

var _selection_count := 0


func _initialize() -> void:
	_test_machine_rows()
	_test_machine_warnings()
	_test_behavior_rows()
	_test_behavior_warnings()
	_test_view()
	_test_icons()
	print("---- %d passed, %d failed ----" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _test_machine_rows() -> void:
	print("[1] 状态机结构行")
	var machine := _build_machine()
	var rows := ArborMindStructure.build_rows(machine)
	_check(rows.size() == 6, "行数为 6，实际 %d" % rows.size())
	_check_labels(rows, ["Player", "Locomotion", "Idle", "Move", "Combat", "Attack"])
	_check_depths(rows, [0, 1, 2, 2, 1, 2])
	_check(_has_mark(rows[0], "根"), "根状态机带“根”标记")
	_check(_has_mark(rows[1], "机"), "Locomotion 带“机”标记")
	_check(_has_mark(rows[2], "初始"), "Idle 带“初始”标记")
	_check(not _has_mark(rows[3], "初始"), "Move 不带“初始”标记")
	_check(String(rows[2].get("path", "")) == "/Player/Locomotion/Idle", "叶子路径正确")
	_check(not String(rows[2].get("detail", "")).is_empty(), "类型名不为空")
	machine.free()


func _test_machine_warnings() -> void:
	print("[2] 状态机配置警告")
	var machine := StateMachine.new()
	machine.name = "Empty"
	var warnings := ArborMindStructure.check_node(machine)
	_check(_contains(warnings, "至少需要一个直接子状态"), "空状态机提示缺少子状态")
	var idle := _probe("Idle")
	var move := _probe("Move")
	machine.add_child(idle)
	machine.add_child(move)
	warnings = ArborMindStructure.check_node(machine)
	_check(_contains(warnings, "没有标记 is_initial"), "缺少初始状态被提示")
	idle.is_initial = true
	move.is_initial = true
	warnings = ArborMindStructure.check_node(machine)
	_check(_contains(warnings, "2 个 is_initial"), "多个初始状态被提示")
	move.is_initial = false
	move.state_id = &"Idle"
	warnings = ArborMindStructure.check_node(machine)
	_check(_contains(warnings, "状态标识重复"), "重复标识被提示")
	var nested := StateMachine.new()
	nested.name = "Nested"
	machine.add_child(nested)
	warnings = ArborMindStructure.check_node(machine)
	_check(_contains(warnings, "不需要 auto_start"), "嵌套机 auto_start 被提示")
	machine.free()


func _test_behavior_rows() -> void:
	print("[3] 行为树结构行")
	var tree := BehaviorTree.new()
	tree.name = "Tree"
	var selector := BTSelector.new()
	selector.name = "Root"
	var sequence := BTSequence.new()
	sequence.name = "Seq"
	var condition := BTCondition.new()
	condition.name = "Has"
	condition.expression = "true"
	var action := _probe_action()
	action.name = "Act"
	sequence.add_child(condition)
	sequence.add_child(action)
	selector.add_child(sequence)
	tree.add_child(selector)
	var rows := ArborMindStructure.build_rows(tree)
	_check(rows.size() == 5, "行数为 5，实际 %d" % rows.size())
	_check_labels(rows, ["Tree", "Root", "Seq", "Has", "Act"])
	_check_depths(rows, [0, 1, 2, 3, 3])
	_check(String(rows[1].get("detail", "")) == "BTSelector", "选择节点类型名正确")
	_check(_has_mark(rows[3], "表达式"), "表达式条件带标记")
	_check(not _has_mark(rows[3], "运行中"), "未执行时没有状态标记")
	tree.run_once(0.1)
	rows = ArborMindStructure.build_rows(tree)
	_check(_has_mark(rows[2], "运行中"), "运行后序列节点标记为运行中")
	tree.free()


func _test_behavior_warnings() -> void:
	print("[4] 行为树配置警告")
	var tree := BehaviorTree.new()
	_check(_contains(ArborMindStructure.check_node(tree), "需要一个根节点"), "空行为树提示缺少根节点")
	var parallel := BTParallel.new()
	_check(_contains(ArborMindStructure.check_node(parallel), "至少需要一个子节点"), "空并行节点被提示")
	var decorator := BTInverter.new()
	_check(_contains(ArborMindStructure.check_node(decorator), "有且仅有一个子节点"), "空装饰器被提示")
	tree.free()
	parallel.free()
	decorator.free()


func _test_view() -> void:
	print("[5] 结构视图实例化")
	var machine := _build_machine()
	var view: VBoxContainer = ArborMindStructureView.new()
	root.add_child(view)
	view.setup(machine)
	_check(view.get_child_count() == 3, "视图包含工具栏、结构树与问题区")
	var tree := view.get("_tree") as Tree
	_check(tree != null and tree.get_root() != null, "结构树已建立根节点")
	_check(tree.get_root().get_child_count() == 1, "结构树只有一个顶层行")
	var top := tree.get_root().get_child(0)
	_check(top.get_icon(0) != null, "结构行带上了图标")
	_check(top.get_icon_max_width(0) == 16, "图标宽度限制为 16")
	_check(top.get_child_count() == 2, "顶层行挂了两台子机")
	view.node_selected.connect(_on_view_selected)
	view.node_selected.connect(_count_selection)
	var first := tree.get_root().get_child(0)
	first.select(0)
	_check(_selected == machine, "选中行发出对应节点")
	_check(_selection_count == 1, "选中一行只发一次跳转信号")
	view.refresh()
	_check(_selection_count == 1, "刷新结构树不会顺带发出跳转信号")
	view.queue_free()
	machine.free()


func _test_icons() -> void:
	print("[6] 结构图标")
	var machine := _build_machine()
	_check(ArborMindStructure.icon_for(machine) != null, "状态机有图标")
	_check(ArborMindStructure.icon_for(machine.get_child(0)) != null, "子状态有图标")
	var sequence := BTSequence.new()
	_check(ArborMindStructure.icon_for(sequence) != null, "顺序节点有图标")
	var custom := ChaseActionProbe.new()
	_check(ArborMindStructure.icon_for(custom) != null, "自定义动作沿用基类图标")
	var plain := Node.new()
	_check(ArborMindStructure.icon_for(plain) == null, "普通节点没有图标")
	plain.free()
	sequence.free()
	custom.free()
	machine.free()


func _on_view_selected(node: Node) -> void:
	_selected = node


func _count_selection(_node: Node) -> void:
	_selection_count += 1


func _build_machine() -> StateMachine:
	var machine := StateMachine.new()
	machine.name = "Player"
	var locomotion := StateMachine.new()
	locomotion.name = "Locomotion"
	var idle := _probe("Idle")
	idle.is_initial = true
	var move := _probe("Move")
	locomotion.add_child(idle)
	locomotion.add_child(move)
	var combat := StateMachine.new()
	combat.name = "Combat"
	var attack := _probe("Attack")
	combat.add_child(attack)
	machine.add_child(locomotion)
	machine.add_child(combat)
	return machine


func _probe(state_name: String) -> SMState:
	var state := ProbeState.new()
	state.name = state_name
	return state


func _probe_action() -> BTAction:
	return ProbeAction.new()


func _check_labels(rows: Array[Dictionary], expected: Array[String]) -> void:
	var labels := PackedStringArray()
	for row in rows:
		labels.append(String(row.get("label", "")))
	_check(labels == PackedStringArray(expected), "标签顺序为 %s" % [labels])


func _check_depths(rows: Array[Dictionary], expected: Array[int]) -> void:
	var ok := rows.size() == expected.size()
	if ok:
		for index in range(rows.size()):
			if int(rows[index].get("depth", 0)) != int(expected[index]):
				ok = false
				break
	_check(ok, "深度序列正确")


func _has_mark(row: Dictionary[String, Variant], mark: String) -> bool:
	var marks: PackedStringArray = row.get("marks", PackedStringArray())
	return marks.has(mark)


func _contains(warnings: PackedStringArray, text: String) -> bool:
	for warning in warnings:
		if warning.find(text) >= 0:
			return true
	return false


func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		print("  [失败] ", message)


##
## 自检用的空状态，只用来搭出层级。
##
class ProbeState extends SMState:
	pass


##
## 自检用的动作节点，固定返回运行中。
##
class ProbeAction extends BTAction:
	## 覆写基类：始终返回运行中。
	func tick(_delta: float) -> BTNode.Status:
		return BTNode.Status.RUNNING


## 自检用的自定义动作，用来确认图标沿继承链回退。
class ChaseActionProbe:
	extends BTAction
