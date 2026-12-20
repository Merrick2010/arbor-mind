@tool
extends VBoxContainer


##
## 节点图视图。
##
## 用 [code]GraphEdit[/code] 把快照里的状态机或行为树画成节点图。[br]
## 激活链与成功为绿，运行中为黄，失败为红，其余为灰。[br]
## 父子连线画成直角折线，分叉呈矩形。[br]
## 只负责渲染与转发选中，取数由调试面板传入。[br]
## 快照每 100 毫秒来一次，因此节点是原地更新的，不会每帧重建。[br]
## 否则用户的缩放与平移会被不断重置。
##


## 点中节点时发出，参数是节点在游戏进程里的实例 ID。
signal node_selected(node_id: int)

## 激活与成功的高亮色。
const ACTIVE_COLOR := Color(0.35, 0.85, 0.45)

## 正在运行节点的高亮色。
const RUNNING_COLOR := Color(1.0, 0.78, 0.25)

## 失败节点的高亮色。
const FAILURE_COLOR := Color(0.92, 0.4, 0.36)

## 普通节点的边框色。
const IDLE_COLOR := Color(0.55, 0.55, 0.58)

## 连线的颜色。
const EDGE_COLOR := Color(0.55, 0.58, 0.62, 0.9)

## 连线的基准宽度，随画布缩放等比放大。
const EDGE_WIDTH: float = 2.0

## 节点底色。
const NODE_COLOR := Color(0.16, 0.16, 0.18)


## 带直角连线的画布。[br]
## 不用 [code]GraphEdit.connect_node[/code] 的内建连线，是因为它只能画直线或曲线，画不出直角。
## 连线画在画布自己的 [method _draw] 里：画布先画网格、再画连线，最后才画子节点，
## 于是一条线始终压在节点下面。节点位置每帧都在变，由视图按需 [method queue_redraw]。
class GraphCanvas extends GraphEdit:
	## 要画的连线，元素是 [code][父节点, 子节点][/code]。
	var links: Array[Array] = []

	## 连线颜色。
	var line_color: Color = Color(0.55, 0.58, 0.62, 0.9)

	## 连线宽度，会随画布缩放。
	var line_width: float = 2.0


	func _draw() -> void:
		for link in links:
			var from_node: GraphNode = link[0]
			var to_node: GraphNode = link[1]
			if not is_instance_valid(from_node) or not is_instance_valid(to_node):
				continue
			# 用端口自身的坐标当端点，线才会正好落在圆点上；节点中垂线会偏半个标题栏。
			var start: Vector2 = from_node.position
			start += from_node.get_output_port_position(0) * from_node.scale
			var end: Vector2 = to_node.position
			end += to_node.get_input_port_position(0) * to_node.scale
			var points := ArborMindGraphLayout.route_points(start, end)
			var from_color: Color = link[2]
			var to_color: Color = link[3]
			# 颜色从父节点过渡到子节点：中间两段各染一半，折线就有了渐变。
			var middle := from_color.lerp(to_color, 0.5)
			var colors := PackedColorArray([from_color, middle, middle, to_color])
			draw_polyline_colors(points, colors, maxf(1.0, line_width * from_node.scale.x), true)

## 画布节点名前缀，选中时据此还原实例 ID。
const NAME_PREFIX := "n"

## 节点标题的字号。
const TITLE_FONT_SIZE: int = 13

## 副标题的字号。
const DETAIL_FONT_SIZE: int = 11

## 节点面板的内边距，与面板样式的 [code]content_margin[/code] 保持一致。
const PANEL_MARGIN: float = 8.0

## 标题与副标题之间留的缝。
const TEXT_GAP: float = 4.0

## 副标题控件的元数据键。
const DETAIL_META := &"detail_label"

## 节点配色状态的元数据键。
const COLOR_META := &"node_color"


## 承载节点与连线的画布。
var _graph: GraphCanvas = null

## 实例 ID 到 [code]GraphNode[/code] 的映射。
var _nodes: Dictionary[int, GraphNode] = {}

## 实例 ID 到节点尺寸的映射，用来算适配视图的包围盒。
var _sizes: Dictionary[int, Vector2] = {}

## 当前画出的连线，形如 [code]"1-2"[/code]，用来判断连线集合是否变化。
var _edges: PackedStringArray = PackedStringArray()

## 当前连线的原始数据，节点重建后据此重连画布。
var _edge_data: Array[Dictionary] = []

## 实例 ID 到节点边框颜色的映射，画连线渐变时取两头的颜色。
var _node_colors: Dictionary[int, Color] = {}

## 最近一次适配视图所用的实例标识。[br]
## 只在新实例出现时重新适配，避免周期性快照打断用户的缩放与平移。
var _fitted_for: int = 0

## 最近渲染的树，供首帧之后补一次重排使用。
var _last_root: Dictionary[String, Variant] = {}

## 是否还欠一次重排。[br]
## 节点刚建出来时不在场景树里，量不到真实尺寸，进树后要按真实尺寸再摆一次。
var _needs_reflow: bool = false


func _init() -> void:
	name = "节点图"
	# 节点名是用户数据，不能被翻译系统改写。
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_build_ui()


## 渲染一棵快照树。[br]
## 传入空字典时只清空画面。
func render(root: Dictionary[String, Variant]) -> void:
	if root.is_empty():
		clear()
		return
	var identity := int(root.get("id", 0))
	var should_fit := identity != _fitted_for
	_needs_reflow = should_fit
	# 先用估算尺寸建节点，再用真实控件尺寸重排一次，避免文字撑开节点后互相压住。
	_last_root = root
	var layout := ArborMindGraphLayout.build(root, _measure_node)
	var rows: Array[Dictionary] = []
	rows.assign(layout.get("nodes", []))
	_apply_rows(rows)
	_apply_edges(layout.get("edges", []))
	# 快照每 100 毫秒来一次，每次都适配视图会让人没法自己缩放和平移。
	if should_fit:
		_fitted_for = identity
		fit_view()
	# 首帧建出来的节点还没进树，只能按估算尺寸摆；进树后真实尺寸会变，
	# 这里补一次重排，避免第一次出现时轻微错位。
	if _needs_reflow:
		_reflow.call_deferred()


## 首帧之后的补排：节点此刻已在场景树里，能取到真实尺寸。
func _reflow() -> void:
	_needs_reflow = false
	if _last_root.is_empty() or _graph == null:
		return
	var layout := ArborMindGraphLayout.build(_last_root, _measure_node)
	_apply_rows(layout.get("nodes", []))
	_apply_edges(layout.get("edges", []))
	# 首次适配用的是估算尺寸，重排后尺寸会变，再适配一次才不会留边或溢出。
	fit_view()


## 清空画布上的节点与连线。
func clear() -> void:
	if _graph == null:
		return
	for child in _graph.get_children():
		if child is GraphNode:
			_graph.remove_child(child)
			child.queue_free()
	_nodes.clear()
	_sizes.clear()
	_edges.clear()
	_edge_data.clear()
	_node_colors.clear()
	if _graph != null:
		_graph.links.clear()
		_graph.queue_redraw()
	_fitted_for = 0


## 当前画出的节点数量。
func get_node_count() -> int:
	return _nodes.size()


## 当前画出的连线数量。
func get_connection_count() -> int:
	return _edges.size()


## 某个节点的画布坐标，用于自检。
func get_node_position(node_id: int) -> Vector2:
	if not _nodes.has(node_id):
		return Vector2.ZERO
	return (_nodes[node_id] as GraphNode).position_offset


## 某个节点的画布尺寸，用于自检。
func get_node_size(node_id: int) -> Vector2:
	return _sizes.get(node_id, Vector2.ZERO)


## 某个节点框里的副标题文字，用于自检。
func get_node_detail(node_id: int) -> String:
	if not _nodes.has(node_id):
		return ""
	var detail: Label = (_nodes[node_id] as GraphNode).get_meta(DETAIL_META)
	if detail == null:
		return ""
	return detail.text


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
	var viewport := _graph.size
	if viewport.x <= 80.0 or viewport.y <= 80.0:
		return
	var zoom := minf((viewport.x - 80.0) / bounds.size.x, (viewport.y - 80.0) / bounds.size.y)
	_graph.zoom = clampf(zoom, 0.45, 1.0)
	var scaled := bounds.size * _graph.zoom
	var margin := (viewport - scaled) * 0.5
	_graph.scroll_offset = bounds.position * _graph.zoom - margin


## 搭建工具栏与节点图画布。
func _build_ui() -> void:
	var toolbar := HBoxContainer.new()
	add_child(toolbar)

	var fit_button := Button.new()
	fit_button.text = "适配视图"
	fit_button.tooltip_text = "缩放到能看见整棵树"
	fit_button.pressed.connect(fit_view)
	toolbar.add_child(fit_button)

	var hint := Label.new()
	hint.text = "绿色：激活或成功；黄色：运行中；红色：失败。滚轮缩放（最大 100%），拖动空白处平移"
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 超长时截断而不是换行：换行会让这一页的最小高度随宽度暴涨。
	hint.clip_text = true
	toolbar.add_child(hint)

	_graph = GraphCanvas.new()
	_graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_graph.show_grid = true
	_graph.minimap_enabled = false
	_graph.right_disconnects = false
	# 滚轮缩放、拖动空白平移；节点只读，不允许拖动连线。
	# 放大上限压到 1.0：GraphEdit 是把整层画布整体放大，字体在 >100% 时会糊。
	_graph.panning_scheme = GraphEdit.SCROLL_ZOOMS
	_graph.zoom_min = 0.25
	_graph.zoom_max = 1.0
	_graph.zoom_step = 1.1
	_graph.show_zoom_label = true
	_graph.connection_lines_curvature = 0.0
	_graph.node_selected.connect(_on_graph_node_selected)
	add_child(_graph)

	_graph.line_color = EDGE_COLOR
	_graph.line_width = EDGE_WIDTH


## 描边层每帧重绘：连线位置取决于节点的实时坐标，缩放、平移、拖动都会改它们。[br]
## 只在视图可见且有连线时重绘，切到别的标签页就不做无用功。
func _process(_delta: float) -> void:
	if _graph == null or _graph.links.is_empty():
		return
	if not is_visible_in_tree():
		return
	_graph.queue_redraw()


## 供布局回调：缺节点就建，返回该节点该占的尺寸。[br]
## 刚建出来的节点还没进树、取不到主题字体，只能按文字度量估。[br]
## 等它进树后控件自己算出的最小尺寸更准（带着标题栏与内边距），取两者的大值。
func _measure_node(row: Dictionary[String, Variant]) -> Vector2:
	var node_id := int(row.get("id", 0))
	if not _nodes.has(node_id):
		_nodes[node_id] = _create_node(row)
	var text_size := _measure_text(row)
	var graph_node: GraphNode = _nodes[node_id]
	if not graph_node.is_inside_tree():
		return text_size
	var actual := graph_node.get_combined_minimum_size()
	if actual.x <= 0.0 or actual.y <= 0.0:
		return text_size
	return Vector2(maxf(actual.x, text_size.x), maxf(actual.y, text_size.y))


## 按文字度量算节点尺寸。[br]
## 用 [code]ThemeDB[/code] 的兜底字体直接量文字，结果与节点是否已进树无关。
func _measure_text(row: Dictionary[String, Variant]) -> Vector2:
	var title_size := _text_size(String(row.get("label", "")), TITLE_FONT_SIZE)
	var detail_size := _text_size(ArborMindGraphLayout.detail_text(row), DETAIL_FONT_SIZE)
	var width := maxf(title_size.x, detail_size.x) + PANEL_MARGIN * 2.0
	var height := title_size.y + detail_size.y + PANEL_MARGIN * 2.0 + TEXT_GAP
	return Vector2(maxf(width, 1.0), maxf(height, 1.0))


## 量一段文字在指定字号下的尺寸。
func _text_size(text: String, font_size: int) -> Vector2:
	var font := ThemeDB.fallback_font
	if font == null:
		return Vector2.ZERO
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	return Vector2(width, font.get_height(font_size))


## 建一个画布节点。
func _create_node(row: Dictionary[String, Variant]) -> GraphNode:
	var node_id := int(row.get("id", 0))
	var graph_node := GraphNode.new()
	graph_node.name = "%s%d" % [NAME_PREFIX, node_id]
	graph_node.title = String(row.get("label", ""))
	graph_node.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED

	var detail := Label.new()
	detail.text = ArborMindGraphLayout.detail_text(row)
	detail.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	detail.add_theme_font_size_override("font_size", DETAIL_FONT_SIZE)
	graph_node.add_child(detail)
	graph_node.set_meta(DETAIL_META, detail)

	var color := _color_for(ArborMindGraphLayout.state_of(row))
	# 第一个子节点就是第一行，左边进、右边出，连线自然从左往右。
	graph_node.set_slot(0, true, 0, color, true, 0, color)
	# GraphNode 把标题与内容分成上下两块分别画底框，默认样式只有内容块有框线，
	# 标题就像浮在框外。这里给两块各配一条边，拼起来正好是完整的一圈。
	graph_node.add_theme_stylebox_override("panel", _panel_style(color))
	graph_node.add_theme_stylebox_override(
		"titlebar", _titlebar_style(color)
	)
	graph_node.add_theme_stylebox_override(
		"titlebar_selected", _titlebar_style(color)
	)
	graph_node.set_meta(COLOR_META, ArborMindGraphLayout.state_of(row))
	_graph.add_child(graph_node)
	return graph_node


## 把布局算出来的文字、配色、坐标与尺寸落到既有控件上。[br]
## 原地更新，不重建节点，否则画布的缩放与平移会被重置。
func _apply_rows(rows: Array[Dictionary]) -> void:
	var alive: Dictionary[int, bool] = {}
	for row in rows:
		var node_id := int(row.get("id", 0))
		alive[node_id] = true
		var graph_node: GraphNode = _nodes.get(node_id)
		if graph_node == null:
			continue
		graph_node.title = String(row.get("label", ""))
		# 这里的 row 是布局产出的行，副标题与配色状态已经算好，直接取用。
		var detail: Label = graph_node.get_meta(DETAIL_META)
		if detail != null:
			detail.text = String(row.get("detail", ""))
		var state := String(row.get("state", "idle"))
		var color := _color_for(state)
		_node_colors[node_id] = color
		if String(graph_node.get_meta(COLOR_META, "")) != state:
			graph_node.set_meta(COLOR_META, state)
			graph_node.add_theme_stylebox_override("panel", _panel_style(color))
			graph_node.add_theme_stylebox_override("titlebar", _titlebar_style(color))
			graph_node.add_theme_stylebox_override(
				"titlebar_selected", _titlebar_style(color)
			)
			graph_node.set_slot(0, true, 0, color, true, 0, color)
		var node_size: Vector2 = row.get("size", Vector2.ZERO)
		if not graph_node.custom_minimum_size.is_equal_approx(node_size):
			graph_node.custom_minimum_size = node_size
		if not graph_node.size.is_equal_approx(node_size):
			graph_node.size = node_size
		var offset: Vector2 = row.get("position", Vector2.ZERO)
		if not graph_node.position_offset.is_equal_approx(offset):
			graph_node.position_offset = offset
		_sizes[node_id] = node_size
	# 快照里已经没有的节点要移除。
	for node_id in _nodes.keys():
		if alive.has(node_id):
			continue
		var stale: GraphNode = _nodes[node_id]
		_graph.remove_child(stale)
		stale.queue_free()
		_nodes.erase(node_id)
		_sizes.erase(node_id)
	# 节点可能新建或删除过，描边层引用的节点要重新绑定。
	_refresh_links()


## 按需重建连线：连线集合变化时才动，避免每个快照都重接一遍。
func _apply_edges(edges: Array[Dictionary]) -> void:
	var wanted := PackedStringArray()
	for edge in edges:
		wanted.append("%d-%d" % [int(edge.get("from", 0)), int(edge.get("to", 0))])
	if wanted == _edges:
		return
	_edges = wanted
	_edge_data = edges.duplicate()
	_refresh_links()


## 按连线数据重建画布的节点对与两端颜色，节点缺失的跳过。[br]
## 节点在 [method _apply_rows] 里可能被重建，因此那里也要再调一次。
func _refresh_links() -> void:
	if _graph == null:
		return
	var links: Array[Array] = []
	for edge in _edge_data:
		var from_id := int(edge.get("from", 0))
		var to_id := int(edge.get("to", 0))
		if not _nodes.has(from_id) or not _nodes.has(to_id):
			continue
		var from_color: Color = _node_colors.get(from_id, IDLE_COLOR)
		var to_color: Color = _node_colors.get(to_id, IDLE_COLOR)
		links.append([_nodes[from_id], _nodes[to_id], from_color, to_color])
	_graph.links = links
	_graph.queue_redraw()


## 生成节点内容块的面板样式：只画左、右、下三条边，上边交给标题栏。[br]
## GraphNode 用面板样式的内容边距布置标题与子节点，这里必须留出来，
## 否则标题会被顶到框外、内容区高度塌成 0。
func _panel_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = NODE_COLOR
	style.border_color = color
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_width_top = 0
	style.corner_radius_bottom_left = 4
	style.corner_radius_bottom_right = 4
	style.content_margin_left = PANEL_MARGIN
	style.content_margin_right = PANEL_MARGIN
	style.content_margin_top = 0
	style.content_margin_bottom = PANEL_MARGIN
	return style


## 生成标题栏样式：只画上、左、右三条边，与内容块的框线拼成完整一圈。
func _titlebar_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = NODE_COLOR
	style.border_color = color
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 0
	style.corner_radius_top_left = 4
	style.corner_radius_top_right = 4
	style.content_margin_left = PANEL_MARGIN
	style.content_margin_right = PANEL_MARGIN
	style.content_margin_top = 4
	style.content_margin_bottom = 2
	return style


## 按节点状态挑边框颜色：激活与成功为绿，运行中为黄，失败为红，其余灰。
func _color_for(state: String) -> Color:
	match state:
		"active", "success":
			return ACTIVE_COLOR
		"running":
			return RUNNING_COLOR
		"failure":
			return FAILURE_COLOR
	return IDLE_COLOR


## 节点图选中节点时把实例 ID 换算成行 ID 发出去。
func _on_graph_node_selected(node: Node) -> void:
	var node_name := String(node.name)
	if not node_name.begins_with(NAME_PREFIX):
		return
	node_selected.emit(int(node_name.trim_prefix(NAME_PREFIX)))
