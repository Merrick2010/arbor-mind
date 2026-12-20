extends SceneTree


##
## 类型化黑板编辑器与多实例对比的无头自检。
##
## 覆盖按类型切换的输入控件、取值转换与对比表。[br]
## 运行：godot --headless --path . --script res://tests/debug_compare_selftest.gd
##


const ArborMindDebugPanel := preload("res://addons/arbor_mind/debug/arbor_mind_debug_panel.gd")


## 断言总数。
var _checks: int = 0

## 失败数量。
var _failures: int = 0


func _initialize() -> void:
	_check_typed_editor()
	_check_compare()
	print("---- 通过 %d 项，失败 %d 项 ----" % [_checks - _failures, _failures])
	quit(1 if _failures > 0 else 0)


## 校验按类型切换控件与取值转换。
func _check_typed_editor() -> void:
	var panel = ArborMindDebugPanel.new()
	panel._board_type = "int"
	panel._apply_value_to_editor(42)
	_check("int 用数字框", panel._value_number.visible and not panel._value_edit.visible, "控件没切换")
	_check("int 取出整数", panel._read_value_editor() == "42", panel._read_value_editor())

	panel._board_type = "float"
	panel._apply_value_to_editor(1.5)
	_check("float 取出小数", panel._read_value_editor().begins_with("1.5"), panel._read_value_editor())

	panel._board_type = "bool"
	panel._apply_value_to_editor(true)
	_check("bool 用勾选框", panel._value_bool.visible and not panel._value_number.visible, "控件没切换")
	_check("bool 取出 true", panel._read_value_editor() == "true", panel._read_value_editor())

	panel._board_type = "string"
	panel._apply_value_to_editor("idle")
	_check("string 用输入框", panel._value_edit.visible, "控件没切换")
	_check("string 原样取出", panel._read_value_editor() == "idle", panel._read_value_editor())
	panel.free()


## 校验对比表的行数与列内容。
func _check_compare() -> void:
	var panel = ArborMindDebugPanel.new()
	var tabs := panel.get_child(1) as TabContainer
	_check("标签页数量", tabs.get_tab_count() == 5, "实际 %d" % tabs.get_tab_count())
	_check("第四页是对比", tabs.get_tab_title(3) == "对比", tabs.get_tab_title(3))
	_check("第五页是时间线", tabs.get_tab_title(4) == "时间线", tabs.get_tab_title(4))
	panel.on_snapshot(_snapshot())
	var root: TreeItem = panel._compare.get_root()
	_check("对比表两行", root.get_child_count() == 2, "实际 %d" % root.get_child_count())
	var first: TreeItem = root.get_child(0)
	_check("对比表标出类型", first.get_text(1) == "状态机", first.get_text(1))
	_check("对比表列出激活路径", first.get_text(2) == "/Player/Idle", first.get_text(2))
	_check("对比表统计黑板项", first.get_text(3) == "2 项", first.get_text(3))
	var second: TreeItem = root.get_child(1)
	_check("对比表标出行为树", second.get_text(1) == "行为树", second.get_text(1))
	_check("对比表显示根状态", second.get_text(2) == "运行中", second.get_text(2))
	panel.free()


## 一份含两台实例的快照。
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
				"board": {"player/hp": 100, "player/alive": true},
				"tree": {
					"id": 1,
					"label": "Player",
					"type": "StateMachine",
					"path": "/Player",
					"state_id": "Player",
					"is_initial": false,
					"active": true,
					"children": [],
				},
			},
			{
				"id": 2,
				"kind": "tree",
				"name": "Tree",
				"path": "/Tree",
				"enabled": true,
				"tick_rate": 10.0,
				"last_status": 2,
				"paused": false,
				"board_id": 0,
				"board": {},
				"tree": {
					"id": 2,
					"label": "Tree",
					"type": "BehaviorTree",
					"path": "/Tree",
					"status": 2,
					"running": true,
					"children": [],
				},
			},
		],
		"problems": [],
		"rejections": [],
		"events": [],
		"watches": [],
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
