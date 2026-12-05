@tool
extends VBoxContainer


##
## 节点图视图。
##
## 用 [code]GraphEdit[/code] 把快照里的状态机或行为树画成节点图，激活路径与正在运行的节点分别着色。[br]
## 只负责渲染与转发选中，取数由调试面板传入。
##


## 点中节点时发出，参数是节点在游戏进程里的实例 ID。
signal node_selected(node_id: int)

## 激活路径的高亮色。
const ACTIVE_COLOR := Color(0.35, 0.85, 0.45)

## 正在运行节点的高亮色。
const RUNNING_COLOR := Color(1.0, 0.78, 0.25)

## 普通节点的边框色。
const IDLE_COLOR := Color(0.55, 0.55, 0.58)

## 画布节点名前缀，选中时据此还原实例 ID。
const NAME_PREFIX := "n"


## 画布。
var _graph: GraphEdit = null

## 实例 ID 到 [code]GraphNode[/code] 的映射。
var _nodes: Dictionary = {}

## 实例 ID 到节点尺寸的映射，用来算适配视图的包围盒。
var _sizes: Dictionary = {}


func _init() -> void:
	name = "节点图"
	_build_ui()


## 渲染一棵快照树。[br]
## 传入空字典时只清空画面。
func render(root: Dictionary) -> void:
	clear()
	if root.is_empty():
		return
	var layout := ArborMindGraphLayout.build(root)
	for row in layout.get("nodes", []):
		_add_node(row)
	for edge in layout.get("edges", []):
		_connect(edge)
	fit_view()


## 清空画布。
func clear() -> void:
	if _graph == null:
		return
	for child in _graph.get_children():
		if child is GraphNode:
			_graph.remove_child(child)
			child.queue_free()
	_nodes.clear()
	_sizes.clear()


## 当前画出的节点数量。
func get_node_count() -> int:
	return _nodes.size()


## 当前画出的连线数量。
func get_connection_count() -> int:
	if _graph == null:
		return 0
	return _graph.get_connection_list().size()


## 某个节点的画布坐标，用于自检。
func get_node_position(node_id: int) -> Vector2:
	if not _nodes.has(node_id):
		return Vector2.ZERO
	return (_nodes[node_id] as GraphNode).position_offset


## 把整张图缩放并滚动到可见范围里。
func fit_view() -> void:
	if _graph == null or _nodes.is_empty():
		return
	var bounds := Rect2()
	var first := true
	for node_id in _nodes:
		var origin: Vector2 = (_nodes[node_id] as GraphNode).position_offset
		var node_size: Vector2 = _sizes.get(node_id, Vector2.ZERO)
		var node_rect := Rect2(origin, node_size)
		bounds = node_rect if first else bounds.merge(node_rect)
		first = false
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return
	var viewport := size
	if viewport.x <= 80.0 or viewport.y <= 80.0:
		return
	var zoom := minf((viewport.x - 80.0) / bounds.size.x, (viewport.y - 80.0) / bounds.size.y)
	_graph.zoom = clampf(zoom, 0.25, 1.0)
	_graph.scroll_offset = (bounds.position - Vector2(40.0, 40.0)) * _graph.zoom


func _build_ui() -> void:
	var toolbar := HBoxContainer.new()
	add_child(toolbar)

	var fit_button := Button.new()
	fit_button.text = "适配视图"
	fit_button.tooltip_text = "缩放到能看见整棵树"
	fit_button.pressed.connect(fit_view)
	toolbar.add_child(fit_button)

	var hint := Label.new()
	hint.text = "绿色是激活路径，黄色是正在运行的节点"
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(hint)

	_graph = GraphEdit.new()
	_graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_graph.show_grid = true
	_graph.minimap_enabled = false
	_graph.right_disconnects = false
	_graph.node_selected.connect(_on_graph_node_selected)
	add_child(_graph)


func _add_node(row: Dictionary) -> void:
	var node_id := int(row.get("id", 0))
	var graph_node := GraphNode.new()
	graph_node.name = "%s%d" % [NAME_PREFIX, node_id]
	graph_node.title = String(row.get("label", ""))
	graph_node.position_offset = row.get("position", Vector2.ZERO)
	graph_node.custom_minimum_size = row.get("size", Vector2.ZERO)

	var detail := Label.new()
	detail.text = String(row.get("detail", ""))
	detail.add_theme_font_size_override("font_size", 11)
	graph_node.add_child(detail)

	var color := _color_for(String(row.get("state", "idle")))
	# 第一个子节点就是第一行，左右各开一个连接口。
	graph_node.set_slot(0, true, 0, color, true, 0, color)
	graph_node.add_theme_stylebox_override("panel", _panel_style(color))
	_graph.add_child(graph_node)
	_nodes[node_id] = graph_node
	_sizes[node_id] = row.get("size", Vector2.ZERO)


func _connect(edge: Dictionary) -> void:
	var from_id := int(edge.get("from", 0))
	var to_id := int(edge.get("to", 0))
	if not _nodes.has(from_id) or not _nodes.has(to_id):
		return
	var from_node: GraphNode = _nodes[from_id]
	var to_node: GraphNode = _nodes[to_id]
	_graph.connect_node(from_node.name, 0, to_node.name, 0)


func _panel_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.16, 0.16, 0.18)
	style.border_color = color
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	return style


func _color_for(state: String) -> Color:
	match state:
		"active":
			return ACTIVE_COLOR
		"running":
			return RUNNING_COLOR
	return IDLE_COLOR


func _on_graph_node_selected(node: Node) -> void:
	var node_name := String(node.name)
	if not node_name.begins_with(NAME_PREFIX):
		return
	node_selected.emit(int(node_name.trim_prefix(NAME_PREFIX)))
