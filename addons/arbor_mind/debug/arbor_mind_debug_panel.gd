@tool
extends VBoxContainer


##
## ArborMind 调试面板。
##
## 左侧是状态机或行为树的结构树，高亮激活路径并标出状态码。[br]
## 右侧是黑板键值表，选中某一项后可以在下方改写运行中的数值。
##


## 状态码对应的中文说明。
const STATUS_NAMES: Dictionary = {
	-1: "未执行",
	0: "成功",
	1: "失败",
	2: "运行中",
}

## 激活路径的高亮色。
const ACTIVE_COLOR := Color(0.35, 0.85, 0.45)

## 正在运行节点的高亮色。
const RUNNING_COLOR := Color(1.0, 0.78, 0.25)

## 节点图视图脚本。
const GRAPH_SCRIPT := preload("res://addons/arbor_mind/debug/arbor_mind_graph_view.gd")


## 该面板所属的调试会话，用来把指令送回游戏进程。
var session: EditorDebuggerSession = null

## 最近一次收到的快照。
var _snapshot: Dictionary = {}

## 当前选中的实例在快照里的序号。
var _instance_index: int = -1

## 当前选中的黑板键。
var _board_path: String = ""

## 当前选中黑板值的类型名，写回时按它转换文本。
var _board_type: String = "string"

## 实例下拉框，列出场景里所有状态机与行为树。
var _instance_picker: OptionButton = null

## 结构树，显示状态层级或行为树节点。
var _structure: Tree = null

## 黑板键值表。
var _board: Tree = null

## 新值输入框。
var _value_edit: LineEdit = null

## 底部状态栏。
var _status_label: Label = null

## 状态机专用操作行。
var _machine_row: HBoxContainer = null

## 转移目标输入框。
var _target_edit: LineEdit = null

## 行为树专用操作行。
var _tree_row: HBoxContainer = null

## 行为树频率输入框。
var _tick_rate_edit: SpinBox = null

## 暂停与继续按钮，按钮文字跟着当前实例的暂停状态变化。
var _pause_button: Button = null

## 表达式输入框。
var _expression_edit: LineEdit = null

## 表达式求值结果。
var _result_label: Label = null

## 三个视图的标签页容器。
var _tabs: TabContainer = null

## 节点图视图。
var _graph_view = null

## 问题列表：配置警告与运行时拒绝转移。
var _problems: Tree = null


func _init() -> void:
	name = "ArborMind"
	custom_minimum_size = Vector2(0, 260)
	_build_ui()


## 收到快照时刷新面板。
func on_snapshot(payload: Dictionary) -> void:
	if int(payload.get("version", 0)) != 1:
		_status_label.text = "快照版本不匹配，请同步更新插件与游戏侧代码"
		return
	_snapshot = payload
	_refresh_instances()
	_render()


## 收到指令回执时更新状态栏。
func on_ack(ack: Dictionary) -> void:
	if not bool(ack.get("ok", false)):
		_status_label.text = "指令失败：%s" % String(ack.get("error", "未知错误"))
		return
	# 求值结果单独显示，别把状态栏挤掉。
	if String(ack.get("op", "")) == "eval":
		_result_label.text = "=> %s（%s）" % [
			String(ack.get("text", "")),
			String(ack.get("type", "")),
		]
		return
	_status_label.text = "指令已执行"


func _build_ui() -> void:
	var toolbar := HBoxContainer.new()
	add_child(toolbar)

	var picker_label := Label.new()
	picker_label.text = "实例"
	toolbar.add_child(picker_label)

	_instance_picker = OptionButton.new()
	_instance_picker.custom_minimum_size = Vector2(260.0, 0.0)
	_instance_picker.item_selected.connect(_on_instance_selected)
	toolbar.add_child(_instance_picker)

	var refresh := Button.new()
	refresh.text = "立即刷新"
	refresh.pressed.connect(_on_refresh_pressed)
	toolbar.add_child(refresh)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_tabs)

	var split := HSplitContainer.new()
	split.name = "结构"
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tabs.add_child(split)

	_structure = Tree.new()
	_structure.columns = 2
	_structure.set_column_title(0, "节点")
	_structure.set_column_title(1, "状态")
	_structure.set_column_expand(0, true)
	_structure.set_column_expand(1, false)
	_structure.set_column_custom_minimum_width(1, 90)
	_structure.hide_root = true
	_structure.item_selected.connect(_on_structure_selected)
	split.add_child(_structure)

	var right := VBoxContainer.new()
	split.add_child(right)

	_board = Tree.new()
	_board.columns = 2
	_board.set_column_title(0, "黑板键")
	_board.set_column_title(1, "值")
	_board.set_column_expand(0, true)
	_board.set_column_expand(1, true)
	_board.hide_root = true
	_board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_board.item_selected.connect(_on_board_selected)
	right.add_child(_board)

	var value_row := HBoxContainer.new()
	right.add_child(value_row)

	var value_label := Label.new()
	value_label.text = "值"
	value_row.add_child(value_label)

	_value_edit = LineEdit.new()
	_value_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_value_edit.placeholder_text = "选中黑板键后在这里输入新值"
	_value_edit.text_submitted.connect(_on_value_submitted)
	value_row.add_child(_value_edit)

	var write_button := Button.new()
	write_button.text = "写入"
	write_button.pressed.connect(_on_write_pressed)
	value_row.add_child(write_button)

	_machine_row = HBoxContainer.new()
	right.add_child(_machine_row)

	var target_label := Label.new()
	target_label.text = "目标"
	_machine_row.add_child(target_label)

	_target_edit = LineEdit.new()
	_target_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_target_edit.placeholder_text = "/Combat/Attack、^ 或 单名"
	_target_edit.text_submitted.connect(_on_transition_submitted)
	_machine_row.add_child(_target_edit)

	var transition_button := Button.new()
	transition_button.text = "发起转移"
	transition_button.pressed.connect(_on_transition_pressed)
	_machine_row.add_child(transition_button)

	var stop_button := Button.new()
	stop_button.text = "停止"
	stop_button.pressed.connect(_on_machine_lifecycle.bind("stop_machine"))
	_machine_row.add_child(stop_button)

	var start_button := Button.new()
	start_button.text = "启动"
	start_button.pressed.connect(_on_machine_lifecycle.bind("start_machine"))
	_machine_row.add_child(start_button)

	_tree_row = HBoxContainer.new()
	right.add_child(_tree_row)

	var rate_label := Label.new()
	rate_label.text = "频率"
	_tree_row.add_child(rate_label)

	_tick_rate_edit = SpinBox.new()
	_tick_rate_edit.min_value = 0.0
	_tick_rate_edit.max_value = 240.0
	_tick_rate_edit.step = 1.0
	_tick_rate_edit.value = 10.0
	_tick_rate_edit.custom_minimum_size = Vector2(90.0, 0.0)
	_tree_row.add_child(_tick_rate_edit)

	var apply_rate := Button.new()
	apply_rate.text = "应用频率"
	apply_rate.pressed.connect(_on_tick_rate_pressed)
	_tree_row.add_child(apply_rate)

	var interrupt_button := Button.new()
	interrupt_button.text = "中断"
	interrupt_button.pressed.connect(_on_tree_op.bind("interrupt"))
	_tree_row.add_child(interrupt_button)

	var restart_button := Button.new()
	restart_button.text = "重启"
	restart_button.pressed.connect(_on_tree_op.bind("restart"))
	_tree_row.add_child(restart_button)

	var control_row := HBoxContainer.new()
	right.add_child(control_row)

	_pause_button = Button.new()
	_pause_button.text = "暂停"
	_pause_button.tooltip_text = "暂停后世界不再自动推进，只响应单步"
	_pause_button.pressed.connect(_on_pause_pressed)
	control_row.add_child(_pause_button)

	var step_button := Button.new()
	step_button.text = "单步"
	step_button.tooltip_text = "手动推进一次 tick"
	step_button.pressed.connect(_on_step_pressed)
	control_row.add_child(step_button)

	var eval_label := Label.new()
	eval_label.text = "表达式"
	control_row.add_child(eval_label)

	_expression_edit = LineEdit.new()
	_expression_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_expression_edit.placeholder_text = "blackboard.get_value(\"hp\")"
	_expression_edit.text_submitted.connect(_on_eval_submitted)
	control_row.add_child(_expression_edit)

	var eval_button := Button.new()
	eval_button.text = "求值"
	eval_button.pressed.connect(_on_eval_pressed)
	control_row.add_child(eval_button)

	_result_label = Label.new()
	_result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_label.text = "可用变量：node、tree、machine、actor、blackboard、state、leaf"
	right.add_child(_result_label)

	_graph_view = GRAPH_SCRIPT.new()
	_graph_view.name = "节点图"
	_graph_view.node_selected.connect(_on_graph_node_selected)
	_tabs.add_child(_graph_view)

	_problems = Tree.new()
	_problems.name = "问题"
	_problems.columns = 2
	_problems.set_column_title(0, "节点")
	_problems.set_column_title(1, "问题")
	_problems.set_column_expand(0, true)
	_problems.set_column_expand(1, true)
	_problems.hide_root = true
	_tabs.add_child(_problems)

	_status_label = Label.new()
	_status_label.text = "等待游戏进程连接…"
	add_child(_status_label)


func _refresh_instances() -> void:
	var instances: Array = _snapshot.get("instances", [])
	var previous := _current_instance()
	_instance_picker.clear()
	for index in instances.size():
		var instance: Dictionary = instances[index]
		var kind := "状态机" if String(instance.get("kind", "")) == "machine" else "行为树"
		_instance_picker.add_item("%s  %s" % [kind, String(instance.get("path", ""))], index)
	if instances.is_empty():
		_instance_index = -1
		return
	_instance_index = 0
	if previous != null:
		for index in instances.size():
			if int(instances[index].get("id", 0)) == int(previous.get("id", 0)):
				_instance_index = index
				break
	_instance_picker.select(_instance_index)


func _render() -> void:
	if _structure == null:
		return
	_structure.clear()
	var instance := _current_instance()
	if instance == null:
		_status_label.text = "没有检测到状态机或行为树"
		_machine_row.visible = false
		_tree_row.visible = false
		_pause_button.text = "暂停"
		_graph_view.render({})
		_render_problems()
		return
	var root := _structure.create_item()
	var tree_data: Dictionary = instance.get("tree", {})
	if String(instance.get("kind", "")) == "machine":
		_render_machine(root, tree_data)
		_machine_row.visible = true
		_tree_row.visible = false
		_status_label.text = "激活路径：%s" % String(instance.get("active_path", ""))
	else:
		_render_behavior(root, tree_data)
		_machine_row.visible = false
		_tree_row.visible = true
		_tick_rate_edit.set_value_no_signal(float(instance.get("tick_rate", 10.0)))
		_status_label.text = "根状态：%s" % _status_text(int(instance.get("last_status", -1)))
	_pause_button.text = "继续" if bool(instance.get("paused", false)) else "暂停"
	_graph_view.render(tree_data)
	_refresh_board()
	_render_problems()


func _render_machine(parent: TreeItem, node: Dictionary) -> void:
	if node.is_empty():
		return
	var item := _structure.create_item(parent)
	item.set_text(0, String(node.get("label", "")))
	item.set_text(1, _machine_mark(node))
	if bool(node.get("active", false)):
		item.set_custom_color(0, ACTIVE_COLOR)
		item.set_custom_color(1, ACTIVE_COLOR)
	item.set_collapsed(false)
	item.set_metadata(0, {"path": String(node.get("path", ""))})
	if not String(node.get("path", "")).is_empty():
		item.set_tooltip_text(0, String(node.get("path", "")))
	for child in node.get("children", []):
		_render_machine(item, child)


func _render_behavior(parent: TreeItem, node: Dictionary) -> void:
	if node.is_empty():
		return
	var item := _structure.create_item(parent)
	item.set_text(0, String(node.get("label", "")))
	item.set_text(1, _status_text(int(node.get("status", -1))))
	if bool(node.get("running", false)):
		item.set_custom_color(0, RUNNING_COLOR)
		item.set_custom_color(1, RUNNING_COLOR)
	item.set_collapsed(not bool(node.get("running", false)))
	for child in node.get("children", []):
		_render_behavior(item, child)


func _machine_mark(node: Dictionary) -> String:
	var marks: PackedStringArray = []
	if bool(node.get("active", false)):
		marks.append("激活")
	if bool(node.get("is_initial", false)):
		marks.append("初始")
	return " ".join(marks)


func _status_text(status: int) -> String:
	return String(STATUS_NAMES.get(status, "未知"))


func _refresh_board() -> void:
	_board.clear()
	var instance := _current_instance()
	if instance == null:
		return
	var values: Dictionary = instance.get("board", {})
	var keys := values.keys()
	keys.sort()
	for key in keys:
		var item := _board.create_item()
		var value: Variant = values[key]
		item.set_text(0, String(key))
		item.set_text(1, _format_value(value))
		item.set_metadata(0, {"path": String(key), "value": value})


## 渲染问题列表：配置警告在前，运行时拒绝转移在后。
func _render_problems() -> void:
	_problems.clear()
	# 先建隐藏的根，后续条目都挂在它下面，否则第一条会被当成根。
	var root := _problems.create_item()
	for item in _snapshot.get("problems", []):
		var row := _problems.create_item(root)
		var path := String(item.get("path", ""))
		row.set_text(0, path.get_file() if not path.is_empty() else "—")
		row.set_text(1, String(item.get("message", "")))
		row.set_tooltip_text(0, path)
	for item in _snapshot.get("rejections", []):
		var row := _problems.create_item(root)
		row.set_text(0, "拒绝转移")
		row.set_text(1, "%s：%s" % [
			String(item.get("target", "")),
			String(item.get("message", "")),
		])


func _current_instance() -> Variant:
	var instances: Array = _snapshot.get("instances", [])
	if _instance_index < 0 or _instance_index >= instances.size():
		return null
	return instances[_instance_index]


func _send(command: Dictionary) -> void:
	if session == null or not session.is_active():
		_status_label.text = "游戏进程未连接"
		return
	session.send_message("arbor_mind:command", [command])


func _on_instance_selected(index: int) -> void:
	_instance_index = index
	_board_path = ""
	_value_edit.text = ""
	_result_label.text = "可用变量：node、tree、machine、actor、blackboard、state、leaf"
	_render()


func _on_structure_selected() -> void:
	var item := _structure.get_selected()
	if item == null:
		return
	var meta: Variant = item.get_metadata(0)
	if not meta is Dictionary:
		return
	var path := String((meta as Dictionary).get("path", ""))
	# 点中状态节点时顺手填好转移目标，避免手敲路径。
	if not path.is_empty():
		_target_edit.text = path


func _on_graph_node_selected(node_id: int) -> void:
	var instance := _current_instance()
	if instance == null:
		return
	var path := _find_path(instance.get("tree", {}), node_id)
	if path.is_empty():
		return
	_target_edit.text = path
	_status_label.text = "已选中 %s" % path


## 在快照树里按实例 ID 找回节点路径。
func _find_path(node: Dictionary, node_id: int) -> String:
	if node.is_empty():
		return ""
	if int(node.get("id", 0)) == node_id:
		return String(node.get("path", ""))
	for child in node.get("children", []):
		var found := _find_path(child, node_id)
		if not found.is_empty():
			return found
	return ""


func _on_refresh_pressed() -> void:
	_send({"op": "snapshot"})


func _on_board_selected() -> void:
	var item := _board.get_selected()
	if item == null:
		return
	var meta: Dictionary = item.get_metadata(0)
	_board_path = String(meta.get("path", ""))
	var value: Variant = meta.get("value", null)
	_board_type = _value_type(value)
	_value_edit.text = _format_value(value)
	_status_label.text = "已选中 %s（%s）" % [_board_path, _board_type]


func _on_write_pressed() -> void:
	var instance := _current_instance()
	if instance == null or _board_path.is_empty():
		_status_label.text = "请先选中一个黑板键"
		return
	_send({
		"op": "set_value",
		"board_id": int(instance.get("board_id", 0)),
		"path": _board_path,
		"value": _value_edit.text,
		"type": _board_type,
	})


func _on_value_submitted(_text: String) -> void:
	_on_write_pressed()


func _on_transition_pressed() -> void:
	var instance := _current_instance()
	if instance == null:
		return
	_send({
		"op": "transition",
		"machine_id": int(instance.get("id", 0)),
		"target": _target_edit.text,
	})


func _on_transition_submitted(_text: String) -> void:
	_on_transition_pressed()


func _on_machine_lifecycle(op: String) -> void:
	var instance := _current_instance()
	if instance == null:
		return
	_send({"op": op, "machine_id": int(instance.get("id", 0))})


func _on_tick_rate_pressed() -> void:
	var instance := _current_instance()
	if instance == null:
		return
	_send({
		"op": "set_tick_rate",
		"tree_id": int(instance.get("id", 0)),
		"value": _tick_rate_edit.value,
	})


func _on_tree_op(op: String) -> void:
	var instance := _current_instance()
	if instance == null:
		return
	_send({"op": op, "tree_id": int(instance.get("id", 0))})


func _on_pause_pressed() -> void:
	var instance := _current_instance()
	if instance == null:
		return
	_send({
		"op": "set_paused",
		"instance_id": int(instance.get("id", 0)),
		"paused": not bool(instance.get("paused", false)),
	})


func _on_step_pressed() -> void:
	var instance := _current_instance()
	if instance == null:
		return
	_send({"op": "step", "instance_id": int(instance.get("id", 0))})


func _on_eval_pressed() -> void:
	var instance := _current_instance()
	if instance == null:
		_status_label.text = "请先选中一个实例"
		return
	if _expression_edit.text.strip_edges().is_empty():
		_status_label.text = "请输入要执行的表达式"
		return
	_send({
		"op": "eval",
		"instance_id": int(instance.get("id", 0)),
		"code": _expression_edit.text,
	})


func _on_eval_submitted(_text: String) -> void:
	_on_eval_pressed()


func _value_type(value: Variant) -> String:
	match typeof(value):
		TYPE_INT:
			return "int"
		TYPE_FLOAT:
			return "float"
		TYPE_BOOL:
			return "bool"
		TYPE_STRING, TYPE_STRING_NAME:
			return "string"
	return "other"


func _format_value(value: Variant) -> String:
	if value is String or value is StringName:
		return String(value)
	return var_to_str(value)
