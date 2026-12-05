extends SceneTree


##
## 节点图与问题总览的无头自检。
##
## 覆盖布局算法、节点图视图、配置问题采集与面板的三个标签页。[br]
## 运行：godot --headless --path . --script res://tests/debug_graph_selftest.gd
##


const PANEL_SCRIPT := preload("res://addons/arbor_mind/debug/arbor_mind_debug_panel.gd")

const GRAPH_SCRIPT := preload("res://addons/arbor_mind/debug/arbor_mind_graph_view.gd")


## 断言总数。
var _checks: int = 0

## 失败数量。
var _failures: int = 0


func _initialize() -> void:
	_check_layout()
	_check_layout_width()
	_check_view()
	_check_problems()
	_check_panel()
	print("---- 通过 %d 项，失败 %d 项 ----" % [_checks - _failures, _failures])
	quit(1 if _failures > 0 else 0)


## 校验布局：节点数、层高、父节点居中与连线数量。
func _check_layout() -> void:
	var layout := ArborMindGraphLayout.build(_machine_tree())
	var nodes: Array = layout.get("nodes", [])
	var edges: Array = layout.get("edges", [])
	_check("布局节点数", nodes.size() == 3, "实际 %d" % nodes.size())
	_check("布局连线数", edges.size() == 2, "实际 %d" % edges.size())
	var root: Dictionary = nodes[0]
	var first: Dictionary = nodes[1]
	_check("根节点在顶行", is_zero_approx(root["position"].y), "y=%.1f" % root["position"].y)
	_check("子节点下沉一层", is_equal_approx(first["position"].y, 80.0), "y=%.1f" % first["position"].y)
	var root_center: float = root["position"].x + root["size"].x * 0.5
	var span_center := 0.0
	for index in range(1, nodes.size()):
		var row: Dictionary = nodes[index]
		span_center += row["position"].x + row["size"].x * 0.5
	span_center /= float(nodes.size() - 1)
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


## 校验节点图视图：建节点、连线、清空与坐标。
func _check_view() -> void:
	var view = GRAPH_SCRIPT.new()
	view.render(_machine_tree())
	_check("视图画出节点", view.get_node_count() == 3, "实际 %d" % view.get_node_count())
	_check("视图画出连线", view.get_connection_count() == 2, "实际 %d" % view.get_connection_count())
	_check("视图记录坐标", view.get_node_position(3).y > 0.0, "y=%.1f" % view.get_node_position(3).y)
	view.render({})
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
	var panel = PANEL_SCRIPT.new()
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
func _machine_tree() -> Dictionary:
	return {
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
	}


## 一份带问题与拒绝记录的快照。
func _snapshot() -> Dictionary:
	return {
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
	}


## 记录一条断言。
func _check(name: String, ok: bool, detail: String = "") -> void:
	_checks += 1
	if ok:
		print("  [ok] %s" % name)
		return
	_failures += 1
	print("  [fail] %s%s" % [name, "" if detail.is_empty() else "（%s）" % detail])
