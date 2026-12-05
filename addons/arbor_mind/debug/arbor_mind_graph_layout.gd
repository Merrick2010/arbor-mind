@tool
class_name ArborMindGraphLayout
extends RefCounted


##
## 节点图布局计算。
##
## 把快照里的树形结构换算成节点图坐标，供 [code]GraphEdit[/code] 直接摆放。[br]
## 纯计算、不创建控件，因此可以在无头环境里自检。
##


## 节点最小宽度。
const NODE_WIDTH_MIN: float = 120.0

## 节点最大宽度。[br]
## 标签过长时不再加宽，避免整张图被一个名字撑开。
const NODE_WIDTH_MAX: float = 260.0

## 节点高度。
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
## 返回 [code]{nodes, edges}[/code]，节点按先父后子的顺序排列。
static func build(root: Dictionary) -> Dictionary:
	if root.is_empty():
		return {"nodes": [], "edges": []}
	var rows: Array[Dictionary] = []
	var edges: Array[Dictionary] = []
	_place(root, 0.0, 0, rows, edges)
	return {"nodes": rows, "edges": edges}


## 摆放一棵子树，返回它占用的水平宽度。
static func _place(
	node: Dictionary,
	left: float,
	depth: int,
	rows: Array[Dictionary],
	edges: Array[Dictionary]
) -> float:
	var size := node_size(node)
	var children: Array = node.get("children", [])
	var span := children_span(children)
	var width := maxf(size.x, span)
	var center := left + width * 0.5
	var position := Vector2(center - size.x * 0.5, float(depth) * (NODE_HEIGHT + V_GAP))
	rows.append(_make_row(node, size, position))
	if children.is_empty():
		return width
	# 子节点在 [left, left + width] 里居中排开，父节点对准它们的整体中心。
	var cursor := left + (width - span) * 0.5
	var from_id := int(node.get("id", 0))
	for child in children:
		var child_span := measure(child)
		_place(child, cursor, depth + 1, rows, edges)
		edges.append({"from": from_id, "to": int(child.get("id", 0))})
		cursor += child_span + H_GAP
	return width


## 计算一棵子树需要的水平宽度。
static func measure(node: Dictionary) -> float:
	var size := node_size(node)
	var children: Array = node.get("children", [])
	return maxf(size.x, children_span(children))


## 计算一排子节点带间距的总宽度。
static func children_span(children: Array) -> float:
	if children.is_empty():
		return 0.0
	var total := 0.0
	for index in children.size():
		total += measure(children[index])
		if index > 0:
			total += H_GAP
	return total


## 按标签长度估算节点尺寸。
static func node_size(node: Dictionary) -> Vector2:
	var label := String(node.get("label", ""))
	var width := clampf(float(label.length()) * CHAR_WIDTH + 28.0, NODE_WIDTH_MIN, NODE_WIDTH_MAX)
	return Vector2(width, NODE_HEIGHT)


## 组装一行节点数据。
static func _make_row(node: Dictionary, size: Vector2, position: Vector2) -> Dictionary:
	return {
		"id": int(node.get("id", 0)),
		"label": String(node.get("label", "")),
		"detail": _detail(node),
		"state": _state(node),
		"path": String(node.get("path", "")),
		"position": position,
		"size": size,
	}


## 生成节点副标题：状态机标激活与初始，行为树标状态码。
static func _detail(node: Dictionary) -> String:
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
static func _state(node: Dictionary) -> String:
	if bool(node.get("active", false)):
		return "active"
	if bool(node.get("running", false)):
		return "running"
	return "idle"
