extends SceneTree


##
## 节点图与问题总览的无头自检。
##
## 覆盖布局算法、节点图视图、配置问题采集与面板的三个标签页。[br]
## 运行：godot --headless --path . --script res://tests/debug_graph_selftest.gd
##


const ArborMindDebugPanel := preload("res://addons/arbor_mind/debug/arbor_mind_debug_panel.gd")

const ArborMindGraphView := preload("res://addons/arbor_mind/debug/arbor_mind_graph_view.gd")


## 断言总数。
var _checks: int = 0

## 失败数量。
var _failures: int = 0


func _initialize() -> void:
	_check_layout()
	_check_layout_width()
	_check_layout_measured()
	_check_routes()
	_check_states()
	_check_view()
	_check_problems()
	_check_panel()
	print("---- 通过 %d 项，失败 %d 项 ----" % [_checks - _failures, _failures])
	quit(1 if _failures > 0 else 0)


## 校验布局：节点数、列位置、父节点垂直居中与连线数量。
func _check_layout() -> void:
	var layout := ArborMindGraphLayout.build(_machine_tree())
	var nodes: Array[Dictionary] = []
	nodes.assign(layout.get("nodes", []))
	var edges: Array[Dictionary] = []
	edges.assign(layout.get("edges", []))
	_check("布局节点数", nodes.size() == 3, "实际 %d" % nodes.size())
	_check("布局连线数", edges.size() == 2, "实际 %d" % edges.size())
	var root: Dictionary[String, Variant] = nodes[0]
	var first: Dictionary[String, Variant] = nodes[1]
	var second: Dictionary[String, Variant] = nodes[2]
	_check(
		"根节点在最左列",
		is_equal_approx(root["position"].x, ArborMindGraphLayout.START_MARGIN),
		"x=%.1f" % root["position"].x
	)
	var root_right: float = root["position"].x + root["size"].x
	_check(
		"子节点右移一列",
		first["position"].x >= root_right + ArborMindGraphLayout.LAYER_GAP - 0.01,
		"x=%.1f" % first["position"].x
	)
	_check(
		"同列子节点左边缘一致",
		is_equal_approx(first["position"].x, second["position"].x),
		"%.1f vs %.1f" % [first["position"].x, second["position"].x]
	)
	var root_center: float = root["position"].y + root["size"].y * 0.5
	var span_center: float = (first["position"].y + second["position"].y + second["size"].y) * 0.5
	_check(
		"父节点对准子树中心",
		absf(root_center - span_center) < 0.5,
		"%.1f vs %.1f" % [root_center, span_center]
	)
	_check("副标题标出激活", String(root.get("detail", "")).contains("激活"), String(root.get("detail", "")))


## 校验宽度：太短抬高到下限，太长截断到上限。
func _check_layout_width() -> void:
	var short_size := ArborMindGraphLayout.node_size({"label": "A"})
	_check("短标签抬到最小宽度", is_equal_approx(short_size.x, 120.0), "%.1f" % short_size.x)
	var long_size := ArborMindGraphLayout.node_size({"label": "x".repeat(120)})
	_check("长标签截断到最大宽度", is_equal_approx(long_size.x, 260.0), "%.1f" % long_size.x)


## 校验按实测尺寸布局：列宽取最宽节点，同列兄弟不重叠。
func _check_layout_measured() -> void:
	# 根节点宽 140，两个子节点分别宽 120 与 180，第二列应宽 180。
	var sizes := {1: Vector2(140.0, 40.0), 2: Vector2(120.0, 72.0), 3: Vector2(180.0, 40.0)}
	var layout := ArborMindGraphLayout.build(
		_machine_tree(),
		func(row: Dictionary[String, Variant]) -> Vector2:
			return sizes[int(row.get("id", 0))]
	)
	var nodes: Array[Dictionary] = []
	nodes.assign(layout.get("nodes", []))
	_check("实测布局节点数", nodes.size() == 3, "实际 %d" % nodes.size())
	var root: Dictionary[String, Variant] = nodes[0]
	var first: Dictionary[String, Variant] = nodes[1]
	var second: Dictionary[String, Variant] = nodes[2]
	_check(
		"列宽按最宽节点算",
		is_equal_approx(
			second["position"].x,
			ArborMindGraphLayout.START_MARGIN + 140.0 + ArborMindGraphLayout.LAYER_GAP
		),
		"x=%.1f" % second["position"].x
	)
	_check(
		"同列节点左对齐",
		is_equal_approx(first["position"].x, second["position"].x),
		"x=%.1f vs %.1f" % [first["position"].x, second["position"].x]
	)
	_check(
		"同列节点等宽",
		is_equal_approx(first["size"].x, second["size"].x),
		"w=%.1f vs %.1f" % [first["size"].x, second["size"].x]
	)
	var first_bottom: float = first["position"].y + first["size"].y
	var second_top: float = second["position"].y
	_check(
		"同列兄弟不重叠",
		first_bottom + ArborMindGraphLayout.SIBLING_GAP <= second_top + 0.01,
		"%.1f > %.1f" % [first_bottom, second_top]
	)
	var root_center: float = root["position"].y + root["size"].y * 0.5
	var span_center: float = (first["position"].y + second_top + second["size"].y) * 0.5
	_check(
		"父节点仍对准子树中心",
		absf(root_center - span_center) < 0.5,
		"%.1f vs %.1f" % [root_center, span_center]
	)


## 校验连线折线：四个点、首末贴合节点边界、中段竖直。
func _check_routes() -> void:
	var start := Vector2(100.0, 50.0)
	var end := Vector2(300.0, 150.0)
	var points := ArborMindGraphLayout.route_points(start, end)
	_check("折线有四个点", points.size() == 4, "实际 %d" % points.size())
	_check("折线从父节点右侧出发", points[0].is_equal_approx(start))
	_check("折线收到子节点左侧", points[3].is_equal_approx(end))
	var bus := start.x + (end.x - start.x) * 0.5
	_check(
		"折线中段竖直且落在两点中间",
		is_equal_approx(points[1].x, bus) and is_equal_approx(points[2].x, bus),
		"x=%.1f vs %.1f" % [points[1].x, bus]
	)
	_check(
		"折线先横后竖再横",
		is_equal_approx(points[1].y, start.y) and is_equal_approx(points[2].y, end.y)
	)
	var overlap := ArborMindGraphLayout.route_points(Vector2(100.0, 0.0), Vector2(90.0, 40.0))
	_check(
		"节点重叠时拐点保留偏移",
		overlap[1].x >= 100.0 + ArborMindGraphLayout.MIN_BUS_OFFSET - 0.01,
		"x=%.1f" % overlap[1].x
	)


## 校验节点配色状态：激活、成功、失败、运行中与未执行。
func _check_states() -> void:
	_check("激活走绿色状态", ArborMindGraphLayout.state_of({"active": true}) == "active")
	_check("成功走绿色状态", ArborMindGraphLayout.state_of({"status": 0}) == "success")
	_check("失败走红色状态", ArborMindGraphLayout.state_of({"status": 1}) == "failure")
	_check("运行中走黄色状态", ArborMindGraphLayout.state_of({"status": 2}) == "running")
	_check("未执行走灰色状态", ArborMindGraphLayout.state_of({"status": -1}) == "idle")


## 校验节点图视图：建节点、连线、清空与坐标。
func _check_view() -> void:
	var view = ArborMindGraphView.new()
	view.render(_machine_tree())
	_check("视图画出节点", view.get_node_count() == 3, "实际 %d" % view.get_node_count())
	_check("视图画出连线", view.get_connection_count() == 2, "实际 %d" % view.get_connection_count())
	var canvas: GraphEdit = view._graph
	_check("连线真的挂到画布上", canvas.links.size() == 2, "实际 %d" % canvas.links.size())
	_check(
		"连线两头都是画布节点",
		canvas.links[0][0] is GraphNode and canvas.links[0][1] is GraphNode
	)
	_check(
		"连线带两端颜色",
		canvas.links[0].size() == 4 and canvas.links[0][2] is Color,
		"实际 %s" % str(canvas.links[0].size())
	)
	_check("视图记录坐标", view.get_node_position(3).x > 0.0, "x=%.1f" % view.get_node_position(3).x)
	_check("视图记录尺寸", view.get_node_size(2).y > 0.0, "size=%s" % view.get_node_size(2))
	var second := view.get_node_position(2)
	var third := view.get_node_position(3)
	var second_bottom: float = second.y + view.get_node_size(2).y
	_check(
		"视图里兄弟节点不重叠",
		second_bottom <= third.y,
		"%.1f > %.1f" % [second_bottom, third.y]
	)
	var detail := view.get_node_detail(2)
	_check("节点有副标题文字", detail != "", "实际 %s" % detail)
	_check("失败节点用红色", view._color_for("failure") == ArborMindGraphView.FAILURE_COLOR)
	_check("成功节点用绿色", view._color_for("success") == ArborMindGraphView.ACTIVE_COLOR)
	_check("运行中节点用黄色", view._color_for("running") == ArborMindGraphView.RUNNING_COLOR)
	var empty: Dictionary[String, Variant] = {}
	view.render(empty)
	_check("空数据清空画面", view.get_node_count() == 0, "实际 %d" % view.get_node_count())
	view.free()


## 校验配置问题采集。
func _check_problems() -> void:
	var machine := StateMachine.new()
	machine.name = "Empty"
	var problems := ArborMindDebug._collect_problems(machine)
	_check("空状态机报问题", problems.size() == 1, "实际 %d" % problems.size())
	_check(
		"问题带路径",
		String(problems[0].get("path", "")) == "Empty",
		String(problems[0].get("path", ""))
	)
	_check(
		"问题内容正确",
		String(problems[0].get("message", "")).contains("至少需要一个直接子状态"),
		String(problems[0].get("message", ""))
	)
	machine.free()


## 校验面板：三个标签页、问题列表行数与图选中回填。
func _check_panel() -> void:
	var panel = ArborMindDebugPanel.new()
	var tabs := panel.get_child(1) as TabContainer
	_check("面板有标签页容器", tabs != null, "第二个子节点不是 TabContainer")
	if tabs != null:
		_check("标签页数量", tabs.get_tab_count() == 5, "实际 %d" % tabs.get_tab_count())
		_check("第一页是结构", tabs.get_tab_title(0) == "结构", tabs.get_tab_title(0))
		_check("第二页是节点图", tabs.get_tab_title(1) == "节点图", tabs.get_tab_title(1))
		_check("第三页是问题", tabs.get_tab_title(2) == "问题", tabs.get_tab_title(2))
	panel.on_snapshot(_snapshot())
	var problems := panel.get_child(1).get_child(2) as Tree
	var root := problems.get_root()
	var rows := root.get_child_count() if root != null else 0
	_check("问题列表两条", rows == 2, "实际 %d" % rows)
	panel._on_graph_node_selected(2)
	_check("选中图节点回填转移目标", panel._target_edit.text == "/Player/Idle", panel._target_edit.text)
	panel.free()


## 一份最小的状态机快照树。
func _machine_tree() -> Dictionary[String, Variant]:
	var tree: Dictionary[String, Variant] = ArborMindDebug.typed({
		"id": 1,
		"label": "Player",
		"type": "StateMachine",
		"path": "/Player",
		"state_id": "Player",
		"is_initial": false,
		"active": true,
		"children": [
			{
				"id": 2,
				"label": "Idle",
				"type": "SMState",
				"path": "/Player/Idle",
				"is_initial": true,
				"active": true,
				"children": [],
			},
			{
				"id": 3,
				"label": "Move",
				"type": "SMState",
				"path": "/Player/Move",
				"is_initial": false,
				"active": false,
				"children": [],
			},
		],
	})
	return tree


## 一份带问题与拒绝记录的快照。
func _snapshot() -> Dictionary[String, Variant]:
	var payload: Dictionary[String, Variant] = ArborMindDebug.typed({
		"version": 1,
		"instances": [
			{
				"id": 1,
				"kind": "machine",
				"name": "Player",
				"path": "/Player",
				"active_path": "/Player/Idle",
				"paused": false,
				"board_id": 0,
				"board": {},
				"tree": _machine_tree(),
			},
		],
		"problems": [
			{"path": "/Player/Move", "message": "没有标记 is_initial 的子状态"},
		],
		"rejections": [
			{"target": "Nope", "message": "未找到同名状态"},
		],
	})
	return payload


## 记录一条断言。
func _check(name: String, ok: bool, detail: String = "") -> void:
	_checks += 1
	if ok:
		print("  [ok] %s" % name)
		return
	_failures += 1
	print("  [fail] %s%s" % [name, "" if detail.is_empty() else "（%s）" % detail])
