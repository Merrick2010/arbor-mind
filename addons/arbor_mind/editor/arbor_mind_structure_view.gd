@tool
extends VBoxContainer


##
## 状态机与行为树的检查器结构视图。
##
## 用两列树形结构展示层级、类型与语义标记，并列出配置问题。[br]
## 选中节点时发出 [code]node_selected[/code]，跳转场景由编辑器插件负责，[br]
## 视图本身不调用编辑器接口，因此可以在无头环境里测试。
##


## 用户在结构树里选中节点时发出。
signal node_selected(node: Node)


## 配置问题的提示颜色。
const WARNING_COLOR := Color(1.0, 0.72, 0.3)


## 结构树控件。
var _tree: Tree = null

## 配置问题提示控件。[br]
## 没有问题时隐藏。
var _warning_label: Label = null

## 当前展示的目标节点。
var _target: Node = null

## 是否正在重建结构树。[br]
## 重建期间忽略选中回调，避免递归重建检查器。
var _refreshing: bool = false


func _init() -> void:
	name = "ArborMindStructure"
	custom_minimum_size = Vector2(0, 220)
	# 这里显示的全是节点名与状态标识，不能被翻译系统改写。
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_build_ui()


## 指定要展示的节点并立即渲染。[br]
## 控件未进场景树时也能建行。
func setup(target: Node) -> void:
	_target = target
	refresh()


## 按当前目标重新构建结构树。
func refresh() -> void:
	if _tree == null:
		return
	_refreshing = true
	_tree.clear()
	_warning_label.visible = false
	if _target == null or not is_instance_valid(_target):
		_refreshing = false
		return
	var root := _tree.create_item()
	# chain[depth] 是该深度对应行的父节点；深度跳跃时退化到最近的已知父节点。
	var chain: Array[TreeItem] = [root]
	for row in ArborMindStructure.build_rows(_target):
		var depth: int = int(row.get("depth", 0))
		while chain.size() <= depth:
			chain.append(chain[chain.size() - 1])
		var item := _populate(chain[depth], row)
		chain.resize(depth + 1)
		chain.append(item)
	# 节点名是用户数据，不能被翻译系统改写。
	ArborMindStructure.disable_tree_translation(_tree)
	_show_warnings()
	_refreshing = false


## 搭建标题栏、结构表与警告区。
func _build_ui() -> void:
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	var title := Label.new()
	title.text = "结构"
	toolbar.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(spacer)
	var refresh_button := Button.new()
	refresh_button.text = "刷新"
	refresh_button.pressed.connect(refresh)
	toolbar.add_child(refresh_button)
	_tree = Tree.new()
	_tree.columns = 2
	_tree.column_titles_visible = true
	_tree.set_column_title(0, "节点")
	_tree.set_column_title(1, "类型与状态")
	_tree.hide_root = true
	_tree.select_mode = Tree.SELECT_ROW
	_tree.custom_minimum_size = Vector2(0, 170)
	_tree.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.item_selected.connect(_on_item_selected)
	add_child(_tree)
	_warning_label = Label.new()
	_warning_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_warning_label.add_theme_color_override("font_color", WARNING_COLOR)
	_warning_label.visible = false
	add_child(_warning_label)


## 把一行结构数据挂到树里，并带上图标与标记。
func _populate(parent: TreeItem, row: Dictionary[String, Variant]) -> TreeItem:
	var item := _tree.create_item(parent)
	if bool(row.get("warning", false)):
		item.set_custom_color(0, WARNING_COLOR)
	item.set_text(0, String(row.get("label", "")))
	var icon := ArborMindStructure.icon_for(row.get("node"))
	if icon != null:
		item.set_icon(0, icon)
		item.set_icon_max_width(0, 16)
	item.set_text(1, _detail_text(row))
	item.set_metadata(0, row.get("node"))
	item.set_tooltip_text(0, String(row.get("path", "")))
	return item


## 拼出第二列的文字：类型与标记。
func _detail_text(row: Dictionary[String, Variant]) -> String:
	var detail := String(row.get("detail", ""))
	var marks: PackedStringArray = row.get("marks", PackedStringArray())
	if marks.is_empty():
		return detail
	return "%s（%s）" % [detail, "、".join(marks)]


## 把配置检查结果写到下方的警告区。
func _show_warnings() -> void:
	var warnings := ArborMindStructure.check_node(_target)
	if warnings.is_empty():
		return
	var lines := PackedStringArray()
	for warning in warnings:
		lines.append("· " + warning)
	_warning_label.text = "配置问题：\n" + "\n".join(lines)
	_warning_label.visible = true


## 选中行变化时把对应节点发出去。
func _on_item_selected() -> void:
	# 重建结构树时 Tree.clear() 也会触发选中回调，这时不能再去切换检查器。
	if _refreshing:
		return
	var item := _tree.get_selected()
	if item == null:
		return
	var node: Node = item.get_metadata(0)
	if node != null and is_instance_valid(node):
		node_selected.emit(node)
