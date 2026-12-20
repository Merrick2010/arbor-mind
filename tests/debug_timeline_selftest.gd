extends SceneTree


##
## 时间线与监视表达式的无头自检。
##
## 覆盖事件环形缓冲、监视求值与面板的时间线页、监视列表。[br]
## 运行：godot --headless --path . --script res://tests/debug_timeline_selftest.gd
##


const ArborMindDebugPanel := preload("res://addons/arbor_mind/debug/arbor_mind_debug_panel.gd")


## 断言总数。
var _checks: int = 0

## 失败数量。
var _failures: int = 0


func _initialize() -> void:
	_check_events()
	_check_watch()
	_check_panel()
	print("---- 通过 %d 项，失败 %d 项 ----" % [_checks - _failures, _failures])
	quit(1 if _failures > 0 else 0)


## 校验事件缓冲：超出上限时丢掉最旧的。
func _check_events() -> void:
	var events: Array[Dictionary] = []
	for index in 5:
		ArborMindDebug.append_event(events, {
			"time": index,
			"kind": "转移",
			"text": "e%d" % index,
		}, 3)
	_check("环形缓冲保留上限条数", events.size() == 3, "实际 %d" % events.size())
	_check("丢弃最旧的记录", String(events[0]["text"]) == "e2", String(events[0]["text"]))


## 校验监视表达式：正常求值与语法错误。
func _check_watch() -> void:
	var machine := _machine()
	var ok_row := ArborMindDebug.evaluate_watch(machine, "leaf.get_state_path()")
	_check("监视表达式求值成功", bool(ok_row.get("ok", false)), String(ok_row.get("text", "")))
	_check("监视结果带类型", String(ok_row.get("type", "")) == "String", String(ok_row.get("type", "")))
	var bad_row := ArborMindDebug.evaluate_watch(machine, "1 +")
	_check("语法错误被拦下", not bool(bad_row.get("ok", true)), "居然成功了")
	_check("错误信息非空", not String(bad_row.get("text", "")).is_empty(), "错误信息为空")
	machine.free()


## 校验面板：时间线页、过滤与监视列表。
func _check_panel() -> void:
	var panel = ArborMindDebugPanel.new()
	var tabs := panel.get_child(1) as TabContainer
	_check("标签页数量", tabs.get_tab_count() == 5, "实际 %d" % tabs.get_tab_count())
	_check("第五页是时间线", tabs.get_tab_title(4) == "时间线", tabs.get_tab_title(4))
	panel.on_snapshot(_snapshot())
	var timeline := tabs.get_child(4).get_child(1) as Tree
	var rows := _row_count(timeline)
	_check("时间线列出两条事件", rows == 2, "实际 %d" % rows)
	panel._timeline_filter.text = "转移"
	panel._on_timeline_filter_changed("转移")
	_check("过滤后只剩一条", _row_count(timeline) == 1, "实际 %d" % _row_count(timeline))
	var watches := panel._watch_tree as Tree
	_check("监视列表一行", _row_count(watches) == 1, "实际 %d" % _row_count(watches))
	panel.free()


## 取一个表格的数据行数。
func _row_count(tree: Tree) -> int:
	var root := tree.get_root()
	return root.get_child_count() if root != null else 0


## 一台只有一个初始状态的状态机。
func _machine() -> StateMachine:
	var machine := StateMachine.new()
	machine.name = "Player"
	machine.auto_start = false
	var state := ProbeState.new()
	state.name = "Idle"
	state.is_initial = true
	machine.add_child(state)
	machine.start()
	return machine


## 一份带事件与监视结果的快照。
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
				"tree": {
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
							"type": "ProbeState",
							"path": "/Player/Idle",
							"state_id": "Idle",
							"is_initial": true,
							"active": true,
							"children": [],
						},
					],
				},
			},
		],
		"problems": [],
		"rejections": [],
		"events": [
			{"time": 1000, "kind": "转移", "text": "/Player/Idle → /Player/Walk（request）"},
			{"time": 1400, "kind": "行为树", "text": "根状态：成功"},
		],
		"watches": [
			{
				"instance_id": 1,
				"code": "leaf.get_state_path()",
				"ok": true,
				"text": "\"/Idle\"",
				"type": "String",
			},
		],
	})
	return payload


## 自检用的空状态。
##
## 只用来搭出一台最小的状态机。
##
class ProbeState extends SMState:
	pass


## 记录一条断言。
func _check(name: String, ok: bool, detail: String = "") -> void:
	_checks += 1
	if ok:
		print("  [ok] %s" % name)
		return
	_failures += 1
	print("  [fail] %s%s" % [name, "" if detail.is_empty() else "（%s）" % detail])
