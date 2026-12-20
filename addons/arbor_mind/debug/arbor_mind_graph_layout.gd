@tool
class_name ArborMindGraphLayout
extends RefCounted


##
## 节点图布局计算。
##
## 把快照里的树形结构换算成节点图坐标，供 [code]GraphEdit[/code] 直接摆放。[br]
## 连线一律从左往右，因此层级沿水平方向展开。[br]
## 同层的兄弟节点上下排开，同一列的节点等宽、左对齐。[br]
## 连线按 [method route_points] 画成直角折线，分叉呈矩形而不是斜线。[br]
## 纯计算、不创建控件，因此可以在无头环境里自检。[br]
## 传入 [code]measure[/code] 可换成真实控件尺寸。
##


## 节点最小宽度，单位像素。
const NODE_WIDTH_MIN: float = 120.0

## 节点最大宽度，单位像素。[br]
## 标签过长时按此截断，不再加宽，避免整张图被一个名字撑开。
const NODE_WIDTH_MAX: float = 260.0

## 没有真实尺寸时使用的节点高度。
const NODE_HEIGHT: float = 46.0

## 相邻两列之间的水平间距。
const LAYER_GAP: float = 64.0

## 同一列里相邻兄弟节点之间的垂直间距。
const SIBLING_GAP: float = 20.0

## 每个字符占的估算宽度，用来按标签长度给节点定宽。
const CHAR_WIDTH: float = 9.0

## 直角折线拐点离父节点右边界的最小距离，节点被拖到重叠时也不至于画成一条竖线。
const MIN_BUS_OFFSET: float = 12.0

## 整张图左上角的留白，保证根节点不会贴着画布边缘。
const START_MARGIN: float = 40.0

## 行为树状态码到中文名称的映射。
const STATUS_NAMES: Dictionary[int, String] = {
	-1: "未执行",
	0: "成功",
	1: "失败",
	2: "运行中",
}


## 把快照里的树换算成节点与连线。[br]
## 返回 [code]{nodes, edges}[/code]，节点按先父后子的顺序排列。[br]
## [param measure] 需要传入形如 [code]func (node: Dictionary) -> Vector2[/code] 的函数。[br]
## 示例参数名 [code]node[/code] 为布局节点字典，返回节点实测尺寸。[br]
## 不传时按标签长度估算。
static func build(
	root: Dictionary[String, Variant],
	measure: Callable = Callable()
) -> Dictionary[String, Variant]:
	if root.is_empty():
		return {"nodes": [], "edges": []}
	var sizes: Dictionary[int, Vector2] = {}
	_collect_sizes(root, measure, sizes)
	# 每棵子树占的高度：自下而上算，父节点再按子树高度垂直居中。
	var extents: Dictionary[int, float] = {}
	_extent(root, sizes, extents)
	# 每层取最宽的节点定列宽，避免长节点压到下一列。
	var layer_widths: Dictionary[int, float] = {}
	_collect_layers(root, 0, sizes, layer_widths)
	var layer_x: Dictionary[int, float] = {}
	var cursor := START_MARGIN
	var layers: Array[int] = []
	layers.assign(layer_widths.keys())
	layers.sort()
	for depth in layers:
		layer_x[depth] = cursor
		cursor += float(layer_widths[depth]) + LAYER_GAP
	var nodes: Array[Dictionary] = []
	var edges: Array[Dictionary] = []
	_place(root, START_MARGIN, 0, sizes, extents, layer_x, layer_widths, nodes, edges)
	return {"nodes": nodes, "edges": edges}


## 按标签长度估算节点尺寸。[br]
## 真实渲染时由调用方传入实测尺寸，这里只用于自检与兜底。
static func node_size(node: Dictionary[String, Variant]) -> Vector2:
	var label := String(node.get("label", ""))
	var width := clampf(float(label.length()) * CHAR_WIDTH + 28.0, NODE_WIDTH_MIN, NODE_WIDTH_MAX)
	return Vector2(width, NODE_HEIGHT)


## 收集每个节点的尺寸。
static func _collect_sizes(
	node: Dictionary[String, Variant],
	measure: Callable,
	sizes: Dictionary[int, Vector2]
) -> void:
	var size: Vector2 = node_size(node)
	if measure.is_valid():
		var measured: Variant = measure.call(node)
		if measured is Vector2:
			size = measured
	sizes[int(node.get("id", 0))] = size
	var children: Array[Dictionary] = []
	children.assign(node.get("children", []))
	for child in children:
		_collect_sizes(child, measure, sizes)


## 自下而上算每棵子树占的高度，写入 [param extents] 并返回该子树高度。
static func _extent(
	node: Dictionary[String, Variant],
	sizes: Dictionary[int, Vector2],
	extents: Dictionary[int, float]
) -> float:
	var node_id := int(node.get("id", 0))
	var own: float = (sizes[node_id] as Vector2).y
	var children: Array[Dictionary] = []
	children.assign(node.get("children", []))
	var total := 0.0
	for index in children.size():
		total += _extent(children[index], sizes, extents)
		if index > 0:
			total += SIBLING_GAP
	var height := maxf(own, total)
	extents[node_id] = height
	return height


## 收集每一层里最宽的节点宽度。
static func _collect_layers(
	node: Dictionary[String, Variant],
	depth: int,
	sizes: Dictionary[int, Vector2],
	layer_widths: Dictionary[int, float]
) -> void:
	var width: float = (sizes[int(node.get("id", 0))] as Vector2).x
	layer_widths[depth] = maxf(float(layer_widths.get(depth, 0.0)), width)
	var children: Array[Dictionary] = []
	children.assign(node.get("children", []))
	for child in children:
		_collect_layers(child, depth + 1, sizes, layer_widths)


## 摆放一棵子树：父节点在列内居中，子节点在子树高度内上下排开。
static func _place(
	node: Dictionary[String, Variant],
	top: float,
	depth: int,
	sizes: Dictionary[int, Vector2],
	extents: Dictionary[int, float],
	layer_x: Dictionary[int, float],
	layer_widths: Dictionary[int, float],
	nodes: Array[Dictionary],
	edges: Array[Dictionary]
) -> void:
	var node_id := int(node.get("id", 0))
	var size: Vector2 = sizes[node_id]
	var height := float(extents[node_id])
	var center := top + height * 0.5
	var layer_width := float(layer_widths[depth])
	# 同一列的节点统一宽度并左对齐，列与列之间就只剩一条右边界、一条左边界，
	# 父子连线画成直角折线时拐点也落在同一条竖线上，整张图呈矩形分叉。
	var draw_size := Vector2(layer_width, size.y)
	var position := Vector2(float(layer_x[depth]), center - size.y * 0.5)
	nodes.append(_make_row(node, draw_size, position))
	var children: Array[Dictionary] = []
	children.assign(node.get("children", []))
	if children.is_empty():
		return
	var total := 0.0
	for index in children.size():
		total += float(extents[int(children[index].get("id", 0))])
		if index > 0:
			total += SIBLING_GAP
	var cursor := top + (height - total) * 0.5
	for child in children:
		var child_id := int(child.get("id", 0))
		_place(child, cursor, depth + 1, sizes, extents, layer_x, layer_widths, nodes, edges)
		edges.append({"from": node_id, "to": child_id})
		cursor += float(extents[child_id]) + SIBLING_GAP


## 组装一行节点数据。
static func _make_row(
	node: Dictionary[String, Variant],
	size: Vector2,
	position: Vector2
) -> Dictionary[String, Variant]:
	return {
		"id": int(node.get("id", 0)),
		"label": String(node.get("label", "")),
		"detail": detail_text(node),
		"state": state_of(node),
		"path": String(node.get("path", "")),
		"position": position,
		"size": size,
	}


## 生成节点副标题：状态机标激活与初始，行为树标状态码。
static func detail_text(node: Dictionary[String, Variant]) -> String:
	var type_name := String(node.get("type", ""))
	if node.has("is_initial"):
		var marks := PackedStringArray()
		if bool(node.get("active", false)):
			marks.append("激活")
		if bool(node.get("is_initial", false)):
			marks.append("初始")
		if marks.is_empty():
			return type_name
		return "%s · %s" % [type_name, " ".join(marks)]
	return "%s · %s" % [
		type_name,
		String(STATUS_NAMES.get(int(node.get("status", -1)), "未知")),
	]


## 归出节点该用哪种高亮色。[br]
## 状态机看 [code]active[/code]，行为树看 [code]status[/code]（0 成功、1 失败、2 运行中）。
static func state_of(node: Dictionary[String, Variant]) -> String:
	if bool(node.get("active", false)):
		return "active"
	match int(node.get("status", -1)):
		0:
			return "success"
		1:
			return "failure"
		2:
			return "running"
	return "idle"


## 把一条父子连线换成直角折线。[br]
## 从父节点右侧中点出发，先水平走到拐点，再垂直对齐子节点，最后水平收到子节点左侧中点。
## 拐点取在两点水平距离的中点，因此同列节点与父节点的连线共用一条竖线。
static func route_points(start: Vector2, end: Vector2) -> PackedVector2Array:
	var bus_x := start.x + maxf(MIN_BUS_OFFSET, (end.x - start.x) * 0.5)
	return PackedVector2Array([
		start,
		Vector2(bus_x, start.y),
		Vector2(bus_x, end.y),
		end,
	])
