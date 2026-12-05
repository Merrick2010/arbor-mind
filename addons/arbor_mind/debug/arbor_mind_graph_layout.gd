@tool
class_name ArborMindGraphLayout
extends RefCounted


##
## 节点图布局计算。
##
## 把快照里的树形结构换算成节点图坐标，供 [code]GraphEdit[/code] 直接摆放。[br]
## 纯计算、不创建控件，因此可以在无头环境里自检；传入 [code]measure[/code] 可换成真实控件尺寸。
##


## 节点最小宽度。
const NODE_WIDTH_MIN: float = 120.0

## 节点最大宽度。[br]
## 标签过长时不再加宽，避免整张图被一个名字撑开。
const NODE_WIDTH_MAX: float = 260.0

## 没有真实尺寸时使用的节点高度。
const NODE_HEIGHT: float = 46.0

## 相邻兄弟节点之间的水平间距。
const H_GAP: float = 28.0

## 上下两层之间的垂直间距。
const V_GAP: float = 34.0

## 每个字符占的估算宽度，用来按标签长度给节点定宽。
const CHAR_WIDTH: float = 9.0

## 状态码对应的中文说明。
const STATUS_NAMES: Dictionary = {
	-1: "未执行",
	0: "成功",
	1: "失败",
	2: "运行中",
}


## 把快照里的树换算成节点与连线。[br]
## 返回 [code]{nodes, edges}[/code]，节点按先父后子的顺序排列。[br]
## [param measure] 接收节点字典、返回 [code]Vector2[/code] 尺寸；不传则按标签长度估算。
static func build(root: Dictionary, measure: Callable = Callable()) -> Dictionary:
	if root.is_empty():
		return {"nodes": [], "edges": []}
	var sizes: Dictionary = {}
	_collect_sizes(root, measure, sizes)
	# 每棵子树占的宽度：自下而上算，父节点再按子树总宽居中。
	var widths: Dictionary = {}
	_extent(root, sizes, widths)
	# 每层的高度取该层最高的节点，避免高节点压到下一层。
	var layer_heights: Dictionary = {}
	_collect_layers(root, 0, sizes, layer_heights)
	var offsets: Dictionary = {}
	var cursor := 0.0
	var layers: Array = layer_heights.keys()
	layers.sort()
	for depth in layers:
		offsets[depth] = cursor
		cursor += float(layer_heights[depth]) + V_GAP
	var nodes: Array[Dictionary] = []
	var edges: Array[Dictionary] = []
	_place(root, 0.0, 0, sizes, widths, offsets, nodes, edges)
	return {"nodes": nodes, "edges": edges}


## 按标签长度估算节点尺寸。[br]
## 真实渲染时由调用方传入实测尺寸，这里只用于自检与兜底。
static func node_size(node: Dictionary) -> Vector2:
	var label := String(node.get("label", ""))
	var width := clampf(float(label.length()) * CHAR_WIDTH + 28.0, NODE_WIDTH_MIN, NODE_WIDTH_MAX)
	return Vector2(width, NODE_HEIGHT)


## 收集每个节点的尺寸。
static func _collect_sizes(node: Dictionary, measure: Callable, sizes: Dictionary) -> void:
	var size: Vector2 = node_size(node)
	if measure.is_valid():
		var measured: Variant = measure.call(node)
		if measured is Vector2:
			size = measured
	sizes[int(node.get("id", 0))] = size
	for child in node.get("children", []):
		_collect_sizes(child, measure, sizes)


## 自下而上算每棵子树占的宽度，写入 [param widths] 并返回该子树宽度。
static func _extent(node: Dictionary, sizes: Dictionary, widths: Dictionary) -> float:
	var node_id := int(node.get("id", 0))
	var own: float = (sizes[node_id] as Vector2).x
	var children: Array = node.get("children", [])
	var total := 0.0
	for index in children.size():
		total += _extent(children[index], sizes, widths)
		if index > 0:
			total += H_GAP
	var width := maxf(own, total)
	widths[node_id] = width
	return width


## 收集每一层里最高的节点高度。
static func _collect_layers(
	node: Dictionary,
	depth: int,
	sizes: Dictionary,
	layer_heights: Dictionary
) -> void:
	var height: float = (sizes[int(node.get("id", 0))] as Vector2).y
	layer_heights[depth] = maxf(float(layer_heights.get(depth, 0.0)), height)
	for child in node.get("children", []):
		_collect_layers(child, depth + 1, sizes, layer_heights)


## 摆放一棵子树：父节点对准子树中心，子节点在子树宽度内居中排开。
static func _place(
	node: Dictionary,
	left: float,
	depth: int,
	sizes: Dictionary,
	widths: Dictionary,
	offsets: Dictionary,
	nodes: Array[Dictionary],
	edges: Array[Dictionary]
) -> void:
	var node_id := int(node.get("id", 0))
	var size: Vector2 = sizes[node_id]
	var width := float(widths[node_id])
	var center := left + width * 0.5
	var position := Vector2(center - size.x * 0.5, float(offsets[depth]))
	nodes.append(_make_row(node, size, position))
	var children: Array = node.get("children", [])
	if children.is_empty():
		return
	var total := 0.0
	for index in children.size():
		total += float(widths[int(children[index].get("id", 0))])
		if index > 0:
			total += H_GAP
	var cursor := left + (width - total) * 0.5
	for child in children:
		var child_id := int(child.get("id", 0))
		_place(child, cursor, depth + 1, sizes, widths, offsets, nodes, edges)
		edges.append({"from": node_id, "to": child_id})
		cursor += float(widths[child_id]) + H_GAP


## 组装一行节点数据。
static func _make_row(node: Dictionary, size: Vector2, position: Vector2) -> Dictionary:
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
static func detail_text(node: Dictionary) -> String:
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
## 状态机用 [code]active[/code]，行为树用 [code]running[/code]，其余是 [code]idle[/code]。
static func state_of(node: Dictionary) -> String:
	if bool(node.get("active", false)):
		return "active"
	if bool(node.get("running", false)):
		return "running"
	return "idle"
