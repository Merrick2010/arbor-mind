extends SceneTree


##
## 黑板无头自检。
##
## 覆盖导出属性、嵌套读写、副本隔离、存盘往返与状态机下发。[br]
## 运行：godot --headless --path . --script res://tests/blackboard_selftest.gd
##


## 通过的断言数量。
var _passed: int = 0

## 失败的断言数量。
var _failures: int = 0


func _initialize() -> void:
	_test_exported()
	_test_initial_content()
	_test_instance_isolation()
	_test_nested_access()
	_test_inspector_write()
	_test_duplicate()
	_test_save_and_load()
	_test_machine_share()
	_test_schema()
	print("通过 %d 项，失败 %d 项" % [_passed, _failures])
	quit(1 if _failures > 0 else 0)


func _test_exported() -> void:
	var board := Blackboard.new()
	var exported := false
	for prop in board.get_property_list():
		if prop.name == "board_content" and prop.usage & PROPERTY_USAGE_EDITOR:
			exported = true
	_check(exported, "board_content 应导出到检查器")


func _test_initial_content() -> void:
	var board := Blackboard.new({"hp": 7, "name": "hero"})
	_check(board.get_value("hp") == 7, "构造参数里的整数应可直接读取")
	_check(board.get_value("name") == "hero", "构造参数里的字符串应可直接读取")


func _test_instance_isolation() -> void:
	var first := Blackboard.new()
	var second := Blackboard.new()
	first.set_value("hp", 1)
	_check(not second.has_value("hp"), "两个黑板的默认数据不应共享")


func _test_nested_access() -> void:
	var board := Blackboard.new()
	board.set_value("player/stats/hp", 10)
	board.set_value("player/name", "hero")
	_check(board.get_value("player/stats/hp") == 10, "嵌套写入后应能按路径读回")
	_check(board.get_value("player/name") == "hero", "同层的其他键应保留")
	_check(board.has_value("player/stats"), "中间层级应作为字典存在")
	_check(board.get_value("player/none", -1) == -1, "缺失路径应返回默认值")
	board.erase_value("player/stats/hp")
	_check(not board.has_value("player/stats/hp"), "删除后路径应不存在")
	board.clear_all()
	_check(board.board_content.is_empty(), "清空后不应残留数据")


func _test_inspector_write() -> void:
	# 模拟检查器直接往 board_content 里塞字典，路径 API 必须能读到。
	var board := Blackboard.new()
	board.board_content["player"] = {"hp": 3, "name": "hero"}
	_check(board.get_value("player/hp") == 3, "直接写入嵌套字典后应能按路径读回")
	board.board_content["world"] = {"seed": 42}
	_check(board.get_value("world/seed") == 42, "新增顶层键后应能按路径读回")


func _test_duplicate() -> void:
	var board := Blackboard.new()
	board.set_value("player/hp", 10)
	var copy := board.duplicate(true) as Blackboard
	copy.set_value("player/hp", 99)
	_check(board.get_value("player/hp") == 10, "深拷贝后改副本不应影响原件")
	_check(copy.get_value("player/hp") == 99, "深拷贝后副本应可独立修改")


func _test_save_and_load() -> void:
	var board := Blackboard.new()
	board.set_value("player/hp", 10)
	board.set_value("flags/alive", true)
	board.set_value("speed", 1.5)
	var path := "user://_board_selftest.tres"
	_check(ResourceSaver.save(board, path) == OK, "黑板应能保存为资源")
	var loaded := ResourceLoader.load(path) as Blackboard
	_check(loaded != null, "保存后的黑板应能重新加载")
	if loaded != null:
		_check(loaded.get_value("player/hp") == 10, "读回后整数应保持一致")
		_check(loaded.get_value("flags/alive") == true, "读回后布尔应保持一致")
		_check(is_equal_approx(loaded.get_value("speed", 0.0), 1.5), "读回后浮点应保持一致")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _test_machine_share() -> void:
	# 检查器里给状态机挂黑板后，子状态与子机都应拿到同一份。
	var board := Blackboard.new()
	board.set_value("hp", 5)
	var machine := StateMachine.new()
	machine.name = "Machine"
	machine.auto_start = false
	machine.blackboard = board
	var idle := ProbeState.new()
	idle.name = "Idle"
	idle.state_id = &"Idle"
	idle.is_initial = true
	var nested := StateMachine.new()
	nested.name = "Nested"
	nested.auto_start = false
	nested.state_id = &"Nested"
	var inner := ProbeState.new()
	inner.name = "Inner"
	inner.state_id = &"Inner"
	nested.add_child(inner)
	machine.add_child(idle)
	machine.add_child(nested)
	root.add_child(machine)
	machine.set_process(false)
	machine.set_physics_process(false)
	# 无头脚本里加入场景树不会同步触发 _ready，这里显式启动以完成收集与下发。
	machine.start()
	_check(idle.get_blackboard() == board, "子状态应拿到检查器指定的黑板")
	_check(nested.get_blackboard() == board, "子机应拿到检查器指定的黑板")
	_check(inner.get_blackboard() == board, "孙状态应拿到检查器指定的黑板")
	_check(board.get_value("hp") == 5, "共享黑板里的数据应保持不变")
	machine.queue_free()


func _test_schema() -> void:
	var board := Blackboard.new()
	var hp_entry := BlackboardEntry.new()
	hp_entry.key = "hp"
	hp_entry.default_value = 10
	board.entries.append(hp_entry)

	_check(board.set_value("hp", 5), "符合声明的类型应写入成功")
	_check(board.get_value("hp") == 5, "写入后应能读到新值")
	_check(not board.set_value("hp", 1.5), "严格模式下类型不符应拒绝写入")
	_check(board.get_value("hp") == 5, "拒绝写入后原值不变")
	_check(board.set_value("hp", 9.0 * 0.0 + 3.0) == false, "浮点写入整数键应被拒绝")

	board.strict = false
	_check(board.set_value("hp", 2.5), "关闭严格模式后应允许写入")
	_check(board.get_value("hp") == 2.5, "放宽后新值生效")

	var loose := Blackboard.new()
	_check(loose.set_value("anything", 1), "没有声明表时不校验类型")

	var typed := Blackboard.new()
	var count_entry := BlackboardEntry.new()
	count_entry.key = "count"
	count_entry.default_value = 1
	typed.entries.append(count_entry)
	typed.set_value("count", 3)
	_check(typed.get_int("count") == 3, "get_int 应读到整数")
	_check(typed.get_float("count") == 3.0, "get_float 应把整数转成浮点")
	_check(typed.get_bool("count"), "get_bool 应把非零整数当成真")
	_check(typed.get_int("missing", 7) == 7, "get_int 缺失时返回默认值")

	var defaults := Blackboard.new()
	var flag_entry := BlackboardEntry.new()
	flag_entry.key = "flags/seen"
	flag_entry.default_value = false
	defaults.entries.append(flag_entry)
	defaults.fill_defaults()
	_check(defaults.has_value("flags/seen"), "fill_defaults 应补齐缺失的声明键")
	_check(defaults.get_value("flags/seen") == false, "补齐的值应是声明的默认值")

	var broken := Blackboard.new()
	var first := BlackboardEntry.new()
	first.key = "dup"
	first.default_value = 0
	var second := BlackboardEntry.new()
	second.key = "dup"
	second.default_value = 0
	var unnamed := BlackboardEntry.new()
	broken.entries.append(first)
	broken.entries.append(second)
	broken.entries.append(unnamed)
	_check(broken.validate().size() >= 2, "validate 应报告重复键与空键名")

	var mismatch := Blackboard.new()
	var expect_int := BlackboardEntry.new()
	expect_int.key = "hp"
	expect_int.default_value = 1
	mismatch.entries.append(expect_int)
	mismatch.set_value("hp", 1)
	mismatch.board_content["hp"] = "wrong"
	_check(mismatch.validate().size() == 1, "validate 应报告现有值与声明类型不符")


func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
		return
	_failures += 1
	printerr("失败：%s" % message)


## 自检用的空状态，只用来搭出一台最小的状态机。
class ProbeState extends SMState:
	pass
