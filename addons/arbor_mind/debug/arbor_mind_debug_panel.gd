@tool
extends VBoxContainer


##
## ArborMind 调试面板。
##
## 左侧是状态机或行为树的结构树，高亮激活路径并标出状态码。[br]
## 右侧是黑板键值表，选中某一项后可以在下方改写运行中的数值。
##


## 行为树状态码到中文名称的映射。
const STATUS_NAMES: Dictionary[int, String] = {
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
const ArborMindGraphView := preload("res://addons/arbor_mind/debug/arbor_mind_graph_view.gd")


## 该面板所属的调试会话，用来把指令送回游戏进程。
var session: EditorDebuggerSession = null

## 最近一次收到的快照。
var _snapshot: Dictionary[String, Variant] = {}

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


## 黑板键值表：键与当前值两列。
var _board: Tree = null

## 新值输入框：字符串与其它类型。
var _value_edit: LineEdit = null

## 新值数字框：int 与 float。
var _value_number: SpinBox = null

## 新值勾选框，仅在选中 bool 类型的键时可见。
var _value_bool: CheckBox = null

## 多实例对比表：实例、类型、状态、黑板项数与问题数。
var _compare: Tree = null

## 底部状态栏，显示连接状态与指令结果。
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

## 结构、节点图、问题、对比、时间线五个标签页的容器。
var _tabs: TabContainer = null

## 节点图视图，把整棵树画成节点与连线。
var _graph_view = null

## 问题列表：配置警告与运行时拒绝转移。
var _problems: Tree = null

## 时间线列表：转移与行为树收尾。
var _timeline: Tree = null

## 时间线过滤框。
var _timeline_filter: LineEdit = null

## 监视表达式输入框。
var _watch_edit: LineEdit = null

## 断点：类型下拉、目标输入与已添加列表。
var _break_kind: OptionButton = null

## 断点目标输入框。
var _break_edit: LineEdit = null

## 已添加的断点说明。
var _break_label: Label = null

## 本地保存的断点列表，元素为 [code]{kind, target}[/code]。
var _breakers: Array[Dictionary] = []

## 时间线回放滑块与说明。
var _replay_slider: HSlider = null

## 回放状态说明。
var _replay_label: Label = null

## 当前回放帧索引。[br]
## -1 表示实时。
var _replay_index: int = -1

## 监视结果列表。
var _watch_tree: Tree = null

## 时间线的起始时刻，用来把绝对刻度换算成相对秒数。
var _timeline_origin: int = 0

## 已经渲染出来的时间线记录键，用来判断能否增量追加。
var _timeline_keys: PackedStringArray = PackedStringArray()

## 是否已经收到过快照。
var _received_snapshot: bool = false

## 已等待的秒数，用于判断要不要提示“收不到数据”。
var _wait_seconds: float = 0.0

## 是否已经提示过「连上但没数据」。
var _wait_warned: bool = false

## 用户手动折叠的结构行路径。[br]
## 快照每 100 毫秒重绘一次结构树，不记住这个的话点了展开/收缩会立刻弹回去。
## 上一次渲染时每一行是折叠还是展开，键是节点路径。[br]
## 快照每 100 毫秒重绘一次结构树，重建后按这份记录还原，
## 否则用户点了展开或收缩，下一帧就被默认规则覆盖回去。
var _fold_state: Dictionary[String, bool] = {}

## 用户当前选中的结构行身份键，重绘后用来恢复选中。
var _selected_key: String = ""


func _init() -> void:
	name = "ArborMind"
	custom_minimum_size = Vector2(0, 150)
	# 面板里显示的都是用户数据，统一关掉自动翻译，避免 Idle 之类被本地化。
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_build_ui()


## 会话已连接却迟迟收不到数据时，提醒用户检查启动方式与场景内容。
func _process(delta: float) -> void:
	if _received_snapshot or _wait_warned:
		return
	if session == null or not session.is_active():
		return
	_wait_seconds += delta
	if _wait_seconds < 3.0:
		return
	_wait_warned = true
	_status_label.text = "调试会话已连接，但没收到数据：请用 F5 运行并调试，且场景里要有状态机或行为树"


## 新会话开始：清掉上一次运行留下的数据，避免界面显示过期内容。
func on_session_started() -> void:
	_snapshot = {}
	_instance_index = -1
	_board_path = ""
	_received_snapshot = false
	_wait_seconds = 0.0
	_wait_warned = false
	_result_label.text = ""
	_refresh_instances()
	_render()
	# 渲染会按“有没有实例”改写状态栏，这里最后再覆盖成会话级提示。
	_status_label.text = "等待游戏数据…"


## 会话结束：保留界面与标签页，只把状态改掉，等下一次运行重新绑定。
func on_session_stopped() -> void:
	_status_label.text = "游戏进程已结束，等待下一次运行"


## 收到快照时刷新面板。
func on_snapshot(payload: Dictionary[String, Variant]) -> void:
	if int(payload.get("version", 0)) != 1:
		_status_label.text = "快照版本不匹配，请同步更新插件与游戏侧代码"
		return
	_snapshot = payload
	_received_snapshot = true
	_wait_warned = false
	_refresh_instances()
	_render()
	_sync_replay_slider()
	_disable_tree_translation()


## 收到指令回执时更新状态栏。
func on_ack(ack: Dictionary[String, Variant]) -> void:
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


## 造一个分区小标题，给左栏与右栏分组用。
func _make_heading(text: String) -> Label:
	var heading := Label.new()
	heading.text = text
	heading.add_theme_font_size_override("font_size", 15)
	heading.add_theme_color_override("font_color", Color(0.86, 0.89, 0.94))
	return heading


## 构建实例选择栏、五个标签页与状态栏。
func _build_ui() -> void:
	var toolbar := HBoxContainer.new()
	add_child(toolbar)

	var picker_label := Label.new()
	picker_label.text = "实例"
	toolbar.add_child(picker_label)

	_instance_picker = OptionButton.new()
	_instance_picker.custom_minimum_size = Vector2(160.0, 0.0)
	_instance_picker.item_selected.connect(_on_instance_selected)
	toolbar.add_child(_instance_picker)

	var refresh := Button.new()
	refresh.text = "立即刷新"
	refresh.pressed.connect(_on_refresh_pressed)
	toolbar.add_child(refresh)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_tabs)

	var page := MarginContainer.new()
	page.name = "结构"
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("margin_left", 6)
	page.add_theme_constant_override("margin_top", 6)
	page.add_theme_constant_override("margin_right", 6)
	page.add_theme_constant_override("margin_bottom", 6)
	_tabs.add_child(page)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 10)
	page.add_child(split)

	_structure = Tree.new()
	_structure.columns = 2
	_structure.set_column_title(0, "节点")
	_structure.set_column_title(1, "状态")
	_structure.set_column_expand(0, true)
	_structure.set_column_expand(1, false)
	_structure.set_column_custom_minimum_width(0, 110)
	_structure.set_column_custom_minimum_width(1, 80)
	_structure.custom_minimum_size = Vector2(140, 88)
	# 不随容器拉伸：左栏按最小宽度固定，多出来的宽度全给右边，避免结构树占满半屏。
	_structure.size_flags_horizontal = Control.SIZE_FILL
	_structure.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_structure.hide_root = true
	_structure.item_selected.connect(_on_structure_selected)

	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 4)
	left.add_child(_make_heading("状态结构"))
	left.add_child(_structure)
	split.add_child(left)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	split.add_child(right)
	right.add_child(_make_heading("黑板"))

	_board = Tree.new()
	_board.columns = 2
	_board.set_column_title(0, "黑板键")
	_board.set_column_title(1, "值")
	_board.set_column_expand(0, true)
	_board.set_column_expand(1, true)
	_board.set_column_expand_ratio(0, 1)
	_board.set_column_expand_ratio(1, 2)
	_board.custom_minimum_size = Vector2(0.0, 64.0)
	_board.hide_root = true
	# 吃掉右栏的富余高度：空白留在表格内部，操作行与监视表就不会被孤零零顶到下面。
	_board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_board.size_flags_stretch_ratio = 1.0
	_board.item_selected.connect(_on_board_selected)
	right.add_child(_board)

	# 操作区整体贴在面板底部：黑板吃掉中间的高度，控件固定在下沿。
	# 外面套一层滚动容器，控件再多也不会把调试栏的最小高度顶起来。
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0.0, 96.0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	# 面板变高时这块跟着长，直到把所有操作行露出来；面板变矮才退回内部滚动。
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = 1.0
	right.add_child(scroll)

	var controls := VBoxContainer.new()
	controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls.add_theme_constant_override("separation", 6)
	scroll.add_child(controls)

	var value_row := HBoxContainer.new()
	controls.add_child(value_row)

	var value_label := Label.new()
	value_label.text = "值"
	value_row.add_child(value_label)

	_value_edit = LineEdit.new()
	_value_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_value_edit.placeholder_text = "选中黑板键后在这里输入新值"
	_value_edit.text_submitted.connect(_on_value_submitted)
	value_row.add_child(_value_edit)

	_value_number = SpinBox.new()
	_value_number.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_value_number.min_value = -1000000.0
	_value_number.max_value = 1000000.0
	_value_number.step = 1.0
	_value_number.visible = false
	value_row.add_child(_value_number)

	_value_bool = CheckBox.new()
	_value_bool.visible = false
	value_row.add_child(_value_bool)

	var write_button := Button.new()
	write_button.text = "写入"
	write_button.pressed.connect(_on_write_pressed)
	value_row.add_child(write_button)

	_machine_row = HBoxContainer.new()
	controls.add_child(_machine_row)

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
	controls.add_child(_tree_row)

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
	controls.add_child(control_row)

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
	controls.add_child(_result_label)

	var watch_row := HBoxContainer.new()
	controls.add_child(watch_row)

	_watch_edit = LineEdit.new()
	_watch_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_watch_edit.placeholder_text = "监视：state_id 或 blackboard.get_value(\"hp\")"
	_watch_edit.text_submitted.connect(_on_watch_submitted)
	watch_row.add_child(_watch_edit)

	var watch_button := Button.new()
	watch_button.text = "监视"
	watch_button.pressed.connect(_on_watch_pressed)
	watch_row.add_child(watch_button)

	var unwatch_button := Button.new()
	unwatch_button.text = "清除"
	unwatch_button.pressed.connect(_on_unwatch_pressed)
	watch_row.add_child(unwatch_button)

	_watch_tree = Tree.new()
	_watch_tree.columns = 2
	_watch_tree.set_column_title(0, "表达式")
	_watch_tree.set_column_title(1, "结果")
	_watch_tree.set_column_expand(0, true)
	_watch_tree.set_column_expand(1, true)
	_watch_tree.custom_minimum_size = Vector2(0.0, 44.0)
	_watch_tree.hide_root = true
	controls.add_child(_watch_tree)

	# 断点行：状态进入与节点 tick 两类，命中后只冻结状态机 / 行为树。
	var break_row := HBoxContainer.new()
	controls.add_child(break_row)

	_break_kind = OptionButton.new()
	_break_kind.add_item("状态进入")
	_break_kind.add_item("节点 tick")
	break_row.add_child(_break_kind)

	_break_edit = LineEdit.new()
	_break_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_break_edit.placeholder_text = "断点目标：/Machine/Combat/Attack 或 *Attack"
	_break_edit.text_submitted.connect(_on_break_submitted)
	break_row.add_child(_break_edit)

	var break_button := Button.new()
	break_button.text = "添加断点"
	break_button.pressed.connect(_on_break_pressed)
	break_row.add_child(break_button)

	var clear_break_button := Button.new()
	clear_break_button.text = "清空断点"
	clear_break_button.pressed.connect(_on_clear_break_pressed)
	break_row.add_child(clear_break_button)

	_break_label = Label.new()
	_break_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_break_label.text = "断点：无"
	controls.add_child(_break_label)

	# 监视控件挪到操作区最上面：紧挨黑板表，读与写分成上下两块。
	controls.move_child(_watch_tree, 0)
	controls.move_child(watch_row, 0)

	_graph_view = ArborMindGraphView.new()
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

	var compare_page := VBoxContainer.new()
	compare_page.name = "对比"
	_tabs.add_child(compare_page)

	_compare = Tree.new()
	_compare.columns = 5
	_compare.set_column_title(0, "实例")
	_compare.set_column_title(1, "类型")
	_compare.set_column_title(2, "状态")
	_compare.set_column_title(3, "黑板")
	_compare.set_column_title(4, "问题")
	_compare.set_column_expand(0, true)
	_compare.set_column_expand(2, true)
	_compare.hide_root = true
	_compare.size_flags_vertical = Control.SIZE_EXPAND_FILL
	compare_page.add_child(_compare)

	var timeline_page := VBoxContainer.new()
	timeline_page.name = "时间线"
	_tabs.add_child(timeline_page)

	var filter_row := HBoxContainer.new()
	timeline_page.add_child(filter_row)

	var filter_label := Label.new()
	filter_label.text = "过滤"
	filter_row.add_child(filter_label)

	_timeline_filter = LineEdit.new()
	_timeline_filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_timeline_filter.placeholder_text = "输入关键字，只看匹配的记录"
	_timeline_filter.text_changed.connect(_on_timeline_filter_changed)
	filter_row.add_child(_timeline_filter)

	_timeline = Tree.new()
	_timeline.columns = 3
	_timeline.set_column_title(0, "时间")
	_timeline.set_column_title(1, "类型")
	_timeline.set_column_title(2, "内容")
	_timeline.set_column_expand(2, true)
	_timeline.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_timeline.hide_root = true
	timeline_page.add_child(_timeline)

	# 回放：拖到某一帧就按那一帧的激活状态着色，拖到最右回到实时。
	var replay_row := HBoxContainer.new()
	timeline_page.add_child(replay_row)

	var replay_title := Label.new()
	replay_title.text = "回放"
	replay_row.add_child(replay_title)

	_replay_slider = HSlider.new()
	_replay_slider.min_value = 0.0
	_replay_slider.max_value = 0.0
	_replay_slider.step = 1.0
	_replay_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_replay_slider.value_changed.connect(_on_replay_changed)
	replay_row.add_child(_replay_slider)

	_replay_label = Label.new()
	_replay_label.text = "实时"
	replay_row.add_child(_replay_label)

	_status_label = Label.new()
	_status_label.text = "等待游戏进程连接…"
	add_child(_status_label)


## 用快照里的实例重建下拉框，尽量保留当前选择。
func _refresh_instances() -> void:
	var instances: Array[Dictionary] = []
	instances.assign(_snapshot.get("instances", []))
	var previous := _current_instance()
	_instance_picker.clear()
	for index in instances.size():
		var instance: Dictionary[String, Variant] = instances[index]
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


## 按当前快照重绘结构页与各标签页。
func _render() -> void:
	if _structure == null:
		return
	_capture_selection()
	_capture_fold_state()
	_structure.clear()
	var instance := _current_instance()
	if instance == null:
		_status_label.text = "没有检测到状态机或行为树"
		_machine_row.visible = false
		_tree_row.visible = false
		_pause_button.text = "暂停"
		var empty: Dictionary[String, Variant] = {}
		_graph_view.render(empty)
		_render_problems()
		_render_watches()
		_render_timeline()
		_render_compare()
		return
	var root := _structure.create_item()
	instance = _replay_instance(instance)
	var tree_data: Dictionary[String, Variant] = instance.get("tree", {})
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
	_restore_fold_state()
	_restore_selection()
	_graph_view.render(tree_data)
	_refresh_board()
	_render_problems()
	_render_watches()
	_render_timeline()
	_render_compare()


## 重绘前记下每一行当前的折叠状态。[br]
## 只在编辑器里重绘，读取的是用户眼前看到的真实状态。
func _capture_fold_state() -> void:
	var root := _structure.get_root()
	if root == null:
		return
	_collect_fold_state(root)


## 递归收集折叠状态。
func _collect_fold_state(item: TreeItem) -> void:
	var key := _item_key(item)
	if not key.is_empty():
		_fold_state[key] = item.is_collapsed()
	var child := item.get_first_child()
	while child != null:
		_collect_fold_state(child)
		child = child.get_next()


## 重绘后按记录还原折叠状态，让用户的操作在下一帧依然有效。
func _restore_fold_state() -> void:
	var root := _structure.get_root()
	if root == null:
		return
	_apply_fold_state(root)


## 递归应用折叠状态。
func _apply_fold_state(item: TreeItem) -> void:
	var key := _item_key(item)
	if not key.is_empty() and _fold_state.has(key):
		item.set_collapsed(bool(_fold_state[key]))
	var child := item.get_first_child()
	while child != null:
		_apply_fold_state(child)
		child = child.get_next()


## 重绘前记下当前选中的行。
func _capture_selection() -> void:
	var item := _structure.get_selected()
	if item == null:
		return
	_selected_key = _item_key(item)


## 重绘后把选中还原回去，避免每次刷新都把用户选的行弄丢。
func _restore_selection() -> void:
	if _selected_key.is_empty():
		return
	var item := _find_structure_item(_structure.get_root(), _selected_key)
	if item == null:
		return
	item.select(0)


## 按身份键在结构树里找一行。
func _find_structure_item(item: TreeItem, key: String) -> TreeItem:
	if item == null:
		return null
	if _item_key(item) == key:
		return item
	var child := item.get_first_child()
	while child != null:
		var found := _find_structure_item(child, key)
		if found != null:
			return found
		child = child.get_next()
	return null


## 取结构行里存的节点路径。
func _item_path(item: TreeItem) -> String:
	if item == null:
		return ""
	var meta: Variant = item.get_metadata(0)
	if not meta is Dictionary:
		return ""
	return String((meta as Dictionary).get("path", ""))


## 取结构行的身份键。[br]
## 状态机用路径，行为树节点没有路径，退回实例 ID。
func _item_key(item: TreeItem) -> String:
	if item == null:
		return ""
	var meta: Variant = item.get_metadata(0)
	if not meta is Dictionary:
		return ""
	var path := String((meta as Dictionary).get("path", ""))
	if not path.is_empty():
		return path
	return "#%d" % int((meta as Dictionary).get("id", 0))


## 关掉六张表格里所有单元格的自动翻译。[br]
## 节点名、路径、状态标识都是用户数据，撞上翻译表里的词会被改写。
func _disable_tree_translation() -> void:
	ArborMindStructure.disable_tree_translation(_structure)
	ArborMindStructure.disable_tree_translation(_board)
	ArborMindStructure.disable_tree_translation(_problems)
	ArborMindStructure.disable_tree_translation(_compare)
	ArborMindStructure.disable_tree_translation(_timeline)
	ArborMindStructure.disable_tree_translation(_watch_tree)


## 往结构树里递归铺开一台状态机。
func _render_machine(parent: TreeItem, node: Dictionary[String, Variant]) -> void:
	if node.is_empty():
		return
	var item := _structure.create_item(parent)
	item.set_text(0, String(node.get("label", "")))
	item.set_text(1, _machine_mark(node))
	if bool(node.get("active", false)):
		item.set_custom_color(0, ACTIVE_COLOR)
		item.set_custom_color(1, ACTIVE_COLOR)
	item.set_collapsed(false)
	var meta_data: Dictionary[String, Variant] = {"path": String(node.get("path", ""))}
	item.set_metadata(0, meta_data)
	if not String(node.get("path", "")).is_empty():
		item.set_tooltip_text(0, String(node.get("path", "")))
	for child in node.get("children", []):
		_render_machine(item, child)


## 往结构树里递归铺开一棵行为树。
func _render_behavior(parent: TreeItem, node: Dictionary[String, Variant]) -> void:
	if node.is_empty():
		return
	var item := _structure.create_item(parent)
	item.set_text(0, String(node.get("label", "")))
	item.set_text(1, _status_text(int(node.get("status", -1))))
	if bool(node.get("running", false)):
		item.set_custom_color(0, RUNNING_COLOR)
		item.set_custom_color(1, RUNNING_COLOR)
	item.set_collapsed(not bool(node.get("running", false)))
	# 行为树节点没有节点路径，用实例 ID 当行的身份，折叠状态才记得住。
	var meta_data: Dictionary[String, Variant] = {"path": "", "id": int(node.get("id", 0))}
	item.set_metadata(0, meta_data)
	for child in node.get("children", []):
		_render_behavior(item, child)


## 生成状态行的标记文字，比如「激活 初始」。
func _machine_mark(node: Dictionary[String, Variant]) -> String:
	var marks: PackedStringArray = []
	if bool(node.get("active", false)):
		marks.append("激活")
	if bool(node.get("is_initial", false)):
		marks.append("初始")
	return " ".join(marks)


## 把状态码翻成中文。
func _status_text(status: int) -> String:
	return String(STATUS_NAMES.get(status, "未知"))


## 用当前实例的黑板值重建黑板表。
func _refresh_board() -> void:
	_board.clear()
	var instance := _current_instance()
	if instance == null:
		return
	var values: Dictionary[String, Variant] = instance.get("board", {})
	var keys := values.keys()
	keys.sort()
	# 先显式建根：不带父节点的 create_item() 第一次建的是根，会吞掉第一行数据。
	var root := _board.create_item()
	for key in keys:
		var item := _board.create_item(root)
		var value: Variant = values[key]
		item.set_text(0, String(key))
		item.set_text(1, _format_value(value))
		var meta_data: Dictionary[String, Variant] = {"path": String(key), "value": value}
		item.set_metadata(0, meta_data)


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


## 渲染监视结果。
func _render_watches() -> void:
	_watch_tree.clear()
	var root := _watch_tree.create_item()
	for row in _snapshot.get("watches", []):
		var item := _watch_tree.create_item(root)
		item.set_text(0, String(row.get("code", "")))
		if bool(row.get("ok", false)):
			item.set_text(1, "%s（%s）" % [String(row.get("text", "")), String(row.get("type", ""))])
		else:
			item.set_text(1, "错误：%s" % String(row.get("text", "")))
			item.set_custom_color(0, Color(1.0, 0.55, 0.55))
			item.set_custom_color(1, Color(1.0, 0.55, 0.55))


## 渲染时间线，按过滤框里的关键字筛选。
## 逐条增量追加而不是整体重建，列表的滚动位置才不会每 100 毫秒被拉回顶部。
func _render_timeline() -> void:
	var keyword := _timeline_filter.text.strip_edges()
	var events: Array[Dictionary] = []
	events.assign(_snapshot.get("events", []))
	if not events.is_empty():
		_timeline_origin = int(events[0].get("time", 0))
	var wanted: Array[Dictionary] = []
	for event in events:
		var kind := String(event.get("kind", ""))
		var content := String(event.get("text", ""))
		if not keyword.is_empty() and not content.contains(keyword) and not kind.contains(keyword):
			continue
		var entry: Dictionary[String, Variant] = {
			"key": "%d|%s|%s" % [int(event.get("time", 0)), kind, content],
			"time": int(event.get("time", 0)),
			"kind": kind,
			"text": content,
		}
		wanted.append(entry)
	if _can_append_timeline(wanted):
		_append_timeline_rows(wanted)
	else:
		_rebuild_timeline_rows(wanted)


## 判断新记录是不是旧记录的纯追加：前缀一致才增量追加。
func _can_append_timeline(wanted: Array[Dictionary]) -> bool:
	if _timeline_keys.is_empty() or wanted.size() < _timeline_keys.size():
		return false
	for index in _timeline_keys.size():
		if String(wanted[index].get("key", "")) != _timeline_keys[index]:
			return false
	return true


## 只追加新出现的记录，已有行的滚动位置保持不变。
func _append_timeline_rows(wanted: Array[Dictionary]) -> void:
	var root := _timeline.get_root()
	if root == null:
		_rebuild_timeline_rows(wanted)
		return
	for index in range(_timeline_keys.size(), wanted.size()):
		_add_timeline_row(root, wanted[index])
		_timeline_keys.append(String(wanted[index].get("key", "")))


## 记录整体变化（环形缓冲丢掉旧事件、改了过滤词）时才重建列表。
func _rebuild_timeline_rows(wanted: Array[Dictionary]) -> void:
	_timeline.clear()
	_timeline_keys.clear()
	var root := _timeline.create_item()
	for entry in wanted:
		_add_timeline_row(root, entry)
		_timeline_keys.append(String(entry.get("key", "")))
	ArborMindStructure.disable_tree_translation(_timeline)


## 建一行时间线记录。
func _add_timeline_row(root: TreeItem, entry: Dictionary[String, Variant]) -> void:
	var item := _timeline.create_item(root)
	item.set_text(0, _format_time(int(entry.get("time", 0))))
	item.set_text(1, String(entry.get("kind", "")))
	item.set_text(2, String(entry.get("text", "")))

## 把绝对毫秒刻度换算成相对起始时刻的秒数。
func _format_time(milliseconds: int) -> String:
	var offset := float(milliseconds - _timeline_origin) / 1000.0
	return "+%.2fs" % offset


## 渲染多实例对比表。
func _render_compare() -> void:
	_compare.clear()
	var root := _compare.create_item()
	# 每个路径上挂了几个问题，用来对照哪台机器配置有问题。
	var counts: Dictionary[String, int] = {}
	for problem in _snapshot.get("problems", []):
		var path := String(problem.get("path", ""))
		counts[path] = int(counts.get(path, 0)) + 1
	for instance in _snapshot.get("instances", []):
		var item := _compare.create_item(root)
		item.set_text(0, String(instance.get("name", "")))
		item.set_tooltip_text(0, String(instance.get("path", "")))
		var kind := String(instance.get("kind", ""))
		item.set_text(1, "状态机" if kind == "machine" else "行为树")
		if kind == "machine":
			item.set_text(2, String(instance.get("active_path", "")))
		else:
			item.set_text(2, _status_text(int(instance.get("last_status", -1))))
		item.set_text(3, "%d 项" % (instance.get("board", {}) as Dictionary).size())
		item.set_text(4, "%d" % _count_problems(counts, String(instance.get("path", ""))))


## 统计某台实例子树下挂了几个问题。
func _count_problems(counts: Dictionary[String, int], path: String) -> int:
	var total := 0
	for key in counts:
		if String(key).begins_with(path):
			total += int(counts[key])
	return total


## 取下拉框当前选中的实例字典，没有实例时返回 null。
func _current_instance() -> Variant:
	var instances: Array[Dictionary] = []
	instances.assign(_snapshot.get("instances", []))
	if _instance_index < 0 or _instance_index >= instances.size():
		return null
	return instances[_instance_index]


## 把指令发给游戏进程。[br]
## 会话未连接时写状态栏。
func _send(command: Dictionary[String, Variant]) -> void:
	if session == null or not session.is_active():
		_status_label.text = "游戏进程未连接"
		return
	session.send_message("arbor_mind:command", [command])


## 切换实例后刷新各页。
func _on_instance_selected(index: int) -> void:
	_instance_index = index
	_board_path = ""
	_value_edit.text = ""
	_result_label.text = "可用变量：node、tree、machine、actor、blackboard、state、leaf"
	_render()


## 结构页选中一行时把路径填进转移目标框。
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


## 点「监视」按钮时提交监视表达式。
func _on_watch_pressed() -> void:
	_submit_watch()


## 点「断点」按钮时添加断点。
func _on_break_pressed() -> void:
	_add_breakpoint()


## 断点输入框回车时添加断点。
func _on_break_submitted(_text: String) -> void:
	_add_breakpoint()


## 点「清除」按钮时清空所有断点。
func _on_clear_break_pressed() -> void:
	_breakers.clear()
	_break_label.text = "断点：无"
	_send({"op": "set_breakpoints", "items": []})


## 按当前选择生成一条断点指令并发出。
func _add_breakpoint() -> void:
	var target := _break_edit.text.strip_edges()
	if target.is_empty():
		_status_label.text = "断点目标不能为空"
		return
	var kind := "state" if _break_kind.selected == 0 else "node"
	for entry in _breakers:
		if String(entry.get("kind", "")) == kind and String(entry.get("target", "")) == target:
			_status_label.text = "断点已存在：%s" % target
			return
	var entry: Dictionary[String, Variant] = {"kind": kind, "target": target}
	_breakers.append(entry)
	_break_label.text = "断点：" + _break_text()
	_send({"op": "set_breakpoints", "items": _breakers.duplicate(true)})


## 生成断点行的说明文字。
func _break_text() -> String:
	var parts := PackedStringArray()
	for entry in _breakers:
		var kind := "状态" if String(entry.get("kind", "")) == "state" else "节点"
		parts.append("%s %s" % [kind, String(entry.get("target", ""))])
	return "、".join(parts)


## 监视输入框回车时提交监视表达式。
func _on_watch_submitted(_text: String) -> void:
	_submit_watch()


## 把当前表达式挂到选中实例上。
func _submit_watch() -> void:
	var instance := _current_instance()
	if instance == null:
		_status_label.text = "先选中一个实例再监视"
		return
	var code := _watch_edit.text.strip_edges()
	if code.is_empty():
		_status_label.text = "监视表达式不能为空"
		return
	_send({"op": "watch", "instance_id": int(instance.get("id", 0)), "code": code})


## 清掉当前实例上所有监视表达式。
func _on_unwatch_pressed() -> void:
	var instance := _current_instance()
	if instance == null:
		return
	for row in _snapshot.get("watches", []):
		if int(row.get("instance_id", 0)) != int(instance.get("id", 0)):
			continue
		_send({
			"op": "unwatch",
			"instance_id": int(instance.get("id", 0)),
			"code": String(row.get("code", "")),
		})


## 拖动回放滑块时切到对应帧，拖到最右端回到实时。
func _on_replay_changed(value: float) -> void:
	var frames: Array[Dictionary] = []
	frames.assign(_snapshot.get("frames", []))
	if frames.size() <= 1:
		_replay_index = -1
		_replay_label.text = "实时"
		return
	var index := int(value)
	# 拖到最右端表示回到实时，避免与“最后一帧”混淆。
	if index >= frames.size() - 1:
		_replay_index = -1
		_replay_label.text = "实时"
	else:
		_replay_index = index
		_replay_label.text = "回放 %d/%d" % [index + 1, frames.size()]
	_render()


## 按回放帧改写实例字典，返回用于渲染的副本。
func _replay_instance(instance: Variant) -> Variant:
	if instance == null or _replay_index < 0:
		return instance
	var frames: Array[Dictionary] = []
	frames.assign(_snapshot.get("frames", []))
	if _replay_index >= frames.size():
		return instance
	var frame: Dictionary[String, Variant] = frames[_replay_index]
	var copy: Dictionary[String, Variant] = ArborMindDebug.typed(
		(instance as Dictionary).duplicate(true)
	)
	var key := str(copy.get("id", 0))
	if String(copy.get("kind", "")) == "machine":
		var path := String(frame.get("machines", {}).get(key, ""))
		copy["active_path"] = path
		_apply_frame_active(copy.get("tree", {}), path)
		return copy
	var info: Dictionary[String, Variant] = ArborMindDebug.typed(
		frame.get("trees", {}).get(key, {})
	)
	copy["last_status"] = int(info.get("status", -1))
	_apply_frame_running(copy.get("tree", {}), String(info.get("running", "")))
	return copy


## 按回放帧的激活路径重算状态机各行的 active 标记。
func _apply_frame_active(node: Dictionary[String, Variant], active_path: String) -> void:
	if node.is_empty():
		return
	var path := String(node.get("path", ""))
	var on_chain: bool = active_path == path or active_path.begins_with(path + "/")
	node["active"] = not path.is_empty() and on_chain
	for child in node.get("children", []):
		_apply_frame_active(child, active_path)


## 把回放帧里的运行标记写回节点字典。
func _apply_frame_running(node: Dictionary[String, Variant], running: String) -> void:
	if node.is_empty():
		return
	node["running"] = not running.is_empty() and String(node.get("path", "")) == running
	for child in node.get("children", []):
		_apply_frame_running(child, running)


## 让滑块的范围与当前帧数保持一致。
func _sync_replay_slider() -> void:
	if _replay_slider == null:
		return
	var frames: Array[Dictionary] = []
	frames.assign(_snapshot.get("frames", []))
	_replay_slider.max_value = maxf(0.0, float(frames.size() - 1))
	if _replay_index < 0:
		_replay_slider.set_value_no_signal(_replay_slider.max_value)
		_replay_label.text = "实时" if frames.size() > 1 else "等待帧"


## 时间线过滤框变化时重绘时间线。
func _on_timeline_filter_changed(_text: String) -> void:
	_render_timeline()
	ArborMindStructure.disable_tree_translation(_timeline)


## 节点图选中节点时把路径填进转移目标框。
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
func _find_path(node: Dictionary[String, Variant], node_id: int) -> String:
	if node.is_empty():
		return ""
	if int(node.get("id", 0)) == node_id:
		return String(node.get("path", ""))
	for child in node.get("children", []):
		var found := _find_path(child, node_id)
		if not found.is_empty():
			return found
	return ""


## 点「立即刷新」时向游戏要一次快照。
func _on_refresh_pressed() -> void:
	_send({"op": "snapshot"})


## 黑板表选中一行时把值填进编辑框。
func _on_board_selected() -> void:
	var item := _board.get_selected()
	if item == null:
		return
	var meta: Dictionary[String, Variant] = item.get_metadata(0)
	_board_path = String(meta.get("path", ""))
	var value: Variant = meta.get("value", null)
	_board_type = _value_type(value)
	_apply_value_to_editor(value)
	_status_label.text = "已选中 %s（%s）" % [_board_path, _board_type]


## 点「写入」时把编辑框的值写回黑板。
func _on_write_pressed() -> void:
	var instance := _current_instance()
	if instance == null or _board_path.is_empty():
		_status_label.text = "请先选中一个黑板键"
		return
	_send({
		"op": "set_value",
		"board_id": int(instance.get("board_id", 0)),
		"path": _board_path,
		"value": _read_value_editor(),
		"type": _board_type,
	})


## 值输入框回车时写回黑板。
func _on_value_submitted(_text: String) -> void:
	_on_write_pressed()


## 点「发起转移」时发出转移指令。
func _on_transition_pressed() -> void:
	var instance := _current_instance()
	if instance == null:
		return
	_send({
		"op": "transition",
		"machine_id": int(instance.get("id", 0)),
		"target": _target_edit.text,
	})


## 目标输入框回车时发起转移。
func _on_transition_submitted(_text: String) -> void:
	_on_transition_pressed()


## 处理「启动」与「停止」按钮。
func _on_machine_lifecycle(op: String) -> void:
	var instance := _current_instance()
	if instance == null:
		return
	_send({"op": op, "machine_id": int(instance.get("id", 0))})


## 点「应用频率」时把新频率发给行为树。
func _on_tick_rate_pressed() -> void:
	var instance := _current_instance()
	if instance == null:
		return
	_send({
		"op": "set_tick_rate",
		"tree_id": int(instance.get("id", 0)),
		"value": _tick_rate_edit.value,
	})


## 处理「中断」与「重启」按钮。
func _on_tree_op(op: String) -> void:
	var instance := _current_instance()
	if instance == null:
		return
	_send({"op": op, "tree_id": int(instance.get("id", 0))})


## 点「暂停 / 继续」时切换冻结状态。
func _on_pause_pressed() -> void:
	var instance := _current_instance()
	if instance == null:
		return
	_send({
		"op": "set_paused",
		"instance_id": int(instance.get("id", 0)),
		"paused": not bool(instance.get("paused", false)),
	})


## 点「单步」时推进一帧。
func _on_step_pressed() -> void:
	var instance := _current_instance()
	if instance == null:
		return
	_send({"op": "step", "instance_id": int(instance.get("id", 0))})


## 点「求值」时把表达式发给游戏。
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


## 表达式输入框回车时求值。
func _on_eval_submitted(_text: String) -> void:
	_on_eval_pressed()


## 按类型切换到合适的编辑控件，并填好当前值。
func _apply_value_to_editor(value: Variant) -> void:
	_value_edit.visible = _board_type == "string" or _board_type == "other"
	_value_number.visible = _board_type == "int" or _board_type == "float"
	_value_bool.visible = _board_type == "bool"
	if _board_type == "bool":
		_value_bool.button_pressed = bool(value)
		return
	if _board_type == "int":
		_value_number.step = 1.0
		_value_number.value = int(value)
		return
	if _board_type == "float":
		_value_number.step = 0.1
		_value_number.value = float(value)
		return
	_value_edit.text = _format_value(value)


## 读出当前可见控件里的值。
func _read_value_editor() -> String:
	if _board_type == "bool":
		return "true" if _value_bool.button_pressed else "false"
	if _board_type == "int":
		return str(int(_value_number.value))
	if _board_type == "float":
		return "%.6f" % _value_number.value
	return _value_edit.text


## 推断值对应的类型名，供写入指令使用。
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


## 把值格式化成面板里显示的文字。
func _format_value(value: Variant) -> String:
	if value is String or value is StringName:
		return String(value)
	if value is Object:
		var object := value as Object
		if object == null:
			return "null"
		return "<%s#%d>" % [object.get_class(), object.get_instance_id()]
	return var_to_str(value)
