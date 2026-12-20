extends SceneTree


##
## 调试面板数据层自检。
##
## 构造状态机与行为树，验证快照结构、黑板摊平与编辑器指令的执行结果。[br]
## 运行：godot --headless --path . --script res://tests/debug_selftest.gd
##


## 通过的断言数。
var _passed: int = 0

## 失败的断言数。
var _failed: int = 0


func _initialize() -> void:
	_check_machine()
	_check_tree()
	_check_panel()
	_check_pause_step_eval()
	_check_breakpoints()
	_check_replay()
	_check_timeline_follow()
	_check_debug_channel()
	print("---- %d passed, %d failed ----" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check_machine() -> void:
	var machine := _build_machine()
	machine.auto_start = false
	root.add_child(machine)
	machine.set_process(false)
	machine.set_physics_process(false)
	machine.set_blackboard(Blackboard.new())
	machine.start()

	var snapshot := ArborMindDebug.build_snapshot(root)
	var instances: Array[Dictionary] = []
	instances.assign(snapshot.get("instances", []))
	_assert_equal(instances.size(), 1, "场景里只上报一个状态机实例")
	var instance: Dictionary[String, Variant] = instances[0]
	_assert_equal(String(instance.get("kind", "")), "machine", "实例类型为状态机")
	_assert_equal(String(instance.get("active_path", "")), "/Player/Locomotion/Idle", "快照带激活路径")

	var tree: Dictionary[String, Variant] = instance.get("tree", {})
	_assert_equal(String(tree.get("label", "")), "Player", "结构树根为状态机节点名")
	var children: Array[Dictionary] = []
	children.assign(tree.get("children", []))
	_assert_equal(children.size(), 2, "根机下有两个子状态")
	var locomotion: Dictionary[String, Variant] = children[0]
	_assert_true(bool(locomotion.get("active", false)), "Locomotion 处于激活状态")
	_assert_true(not bool(children[1].get("active", false)), "Combat 未激活")
	var locomotion_children: Array[Dictionary] = []
	locomotion_children.assign(locomotion.get("children", []))
	_assert_true(bool(locomotion_children[0].get("active", false)), "Idle 为激活叶子")
	_assert_true(not bool(locomotion_children[1].get("active", false)), "Move 未激活")

	var board: Blackboard = machine.get_blackboard()
	board.set_value("stats/hp", 100)
	board.set_value("stats/name", "slime")
	var flat := ArborMindDebug.flatten_board(board)
	_assert_equal(flat.get("stats/hp", null), 100, "黑板摊平保留整数值")
	_assert_equal(flat.get("stats/name", null), "slime", "黑板摊平保留字符串值")

	var ack := ArborMindDebug.apply_command(root, {
		"op": "set_value",
		"board_id": board.get_instance_id(),
		"path": "stats/hp",
		"value": "42",
		"type": "int",
	})
	_assert_true(bool(ack.get("ok", false)), "写入黑板返回成功")
	_assert_equal(board.get_value("stats/hp"), 42, "写入后黑板值为新值")

	ack = ArborMindDebug.apply_command(root, {
		"op": "transition",
		"machine_id": machine.get_instance_id(),
		"target": "/Locomotion/Move",
	})
	_assert_true(bool(ack.get("ok", false)), "发起转移返回成功")
	_assert_equal(machine.get_active_path(), "/Player/Locomotion/Move", "指令可切换状态")

	ack = ArborMindDebug.apply_command(root, {
		"op": "transition",
		"machine_id": 0,
		"target": "Move",
	})
	_assert_true(not bool(ack.get("ok", true)), "目标状态机不存在时返回失败")
	ack = ArborMindDebug.apply_command(root, {"op": "no_such_op"})
	_assert_true(not bool(ack.get("ok", true)), "未知指令返回失败")

	machine.queue_free()


func _check_tree() -> void:
	var tree := BehaviorTree.new()
	tree.name = "Tree"
	tree.tick_rate = 10.0
	var selector := BTSequence.new()
	selector.name = "Root"
	selector.reactive = true
	var condition := ProbeCondition.new()
	condition.name = "HasTarget"
	var action := ProbeAction.new()
	action.name = "Chase"
	action.result = BTNode.Status.RUNNING
	selector.add_child(condition)
	selector.add_child(action)
	tree.add_child(selector)
	root.add_child(tree)
	tree.set_process(false)
	tree.set_physics_process(false)
	tree.get_blackboard().set_value("hp", 5)
	tree.run_once(0.1)

	var snapshot := ArborMindDebug.build_snapshot(root)
	var instance := _find_instance(snapshot, "tree")
	_assert_true(not instance.is_empty(), "快照里能找到行为树")
	var node: Dictionary[String, Variant] = instance.get("tree", {})
	_assert_equal(String(node.get("label", "")), "Root", "行为树结构根为根节点名")
	_assert_equal(int(node.get("status", -1)), int(BTNode.Status.RUNNING), "根节点记录运行状态")
	var children: Array[Dictionary] = []
	children.assign(node.get("children", []))
	_assert_equal(int(children[0].get("status", -1)), int(BTNode.Status.SUCCESS), "条件节点记录成功")
	_assert_true(bool(children[1].get("running", false)), "运行中的叶子被标记")
	_assert_true(not bool(children[0].get("running", false)), "未运行的节点不被标记")

	var ack := ArborMindDebug.apply_command(root, {
		"op": "set_tick_rate",
		"tree_id": tree.get_instance_id(),
		"value": 30.0,
	})
	_assert_true(bool(ack.get("ok", false)), "修改频率返回成功")
	_assert_equal(tree.tick_rate, 30.0, "频率被写入行为树")

	ack = ArborMindDebug.apply_command(root, {"op": "interrupt", "tree_id": tree.get_instance_id()})
	_assert_true(bool(ack.get("ok", false)), "中断指令返回成功")
	_assert_equal(int(tree.get_last_status()), int(BTNode.Status.FAILURE), "中断后状态回到失败")

	tree.queue_free()


func _check_panel() -> void:
	var machine := StateMachine.new()
	machine.name = "Player"
	machine.state_id = &"Player"
	var idle := ProbeState.new()
	idle.name = "Idle"
	idle.state_id = &"Idle"
	idle.is_initial = true
	machine.add_child(idle)
	machine.auto_start = false
	root.add_child(machine)
	machine.set_blackboard(Blackboard.new())
	machine.get_blackboard().set_value("hp", 100)
	machine.start()

	var script: Script = load("res://addons/arbor_mind/debug/arbor_mind_debug_panel.gd")
	var panel: Node = script.new()
	root.add_child(panel)
	panel.on_snapshot(ArborMindDebug.build_snapshot(root))
	_assert_equal(panel.get_child_count(), 3, "面板构建出工具栏、内容区与状态栏")
	var board: Tree = panel.get("_board")
	var board_root := board.get_root()
	_assert_true(board_root != null, "黑板表格有根条目")
	var current: Variant = panel.call("_current_instance")
	var board_size := 0
	if current is Dictionary:
		board_size = (current as Dictionary).get("board", {}).size()
	_assert_equal(board_root.get_child_count(), board_size, "黑板表格按摊平路径逐行展示")
	var ack_payload: Dictionary[String, Variant] = {"ok": false, "error": "黑板不存在"}
	panel.on_ack(ack_payload)
	var label: Label = panel.get("_status_label")
	_assert_true(label.text.contains("黑板不存在"), "回执失败原因显示在状态栏")

	# 折叠与选中要在周期性重绘后保留，否则用户点了会立刻弹回。
	var structure: Tree = panel.get("_structure")
	var top := structure.get_root().get_first_child()
	_assert_true(top != null, "结构树有节点行")
	top.set_collapsed(true)
	top.select(0)
	panel.on_snapshot(ArborMindDebug.build_snapshot(root))
	var rebuilt := structure.get_root().get_first_child()
	_assert_true(rebuilt.is_collapsed(), "重绘后保留折叠状态")
	_assert_true(structure.get_selected() != null, "重绘后保留选中行")

	# 行为树节点没有节点路径，行的身份靠实例 ID，折叠与选中同样要保住。
	var tree := BehaviorTree.new()
	tree.name = "Guard"
	tree.tick_rate = 10.0
	var sequence := BTSequence.new()
	sequence.name = "Root"
	for index in 3:
		var action := ProbeAction.new()
		action.name = "Step%d" % index
		sequence.add_child(action)
	tree.add_child(sequence)
	root.add_child(tree)
	var tree_script: Script = load("res://addons/arbor_mind/debug/arbor_mind_debug_panel.gd")
	var tree_panel: Node = tree_script.new()
	root.add_child(tree_panel)
	var snapshot := ArborMindDebug.build_snapshot(root)
	var tree_index := -1
	var instances: Array[Dictionary] = []
	instances.assign(snapshot.get("instances", []))
	for index in instances.size():
		if String((instances[index] as Dictionary).get("kind", "")) == "tree":
			tree_index = index
	_assert_true(tree_index >= 0, "快照里能找到行为树实例")
	tree_panel.set("_instance_index", tree_index)
	tree_panel.on_snapshot(snapshot)
	var tree_structure: Tree = tree_panel.get("_structure")
	var tree_root := tree_structure.get_root().get_first_child()
	_assert_true(tree_root != null, "行为树结构树有节点行")
	tree_root.set_collapsed(false)
	tree_root.select(0)
	tree_panel.on_snapshot(snapshot)
	var tree_rebuilt := tree_structure.get_root().get_first_child()
	_assert_true(not tree_rebuilt.is_collapsed(), "行为树重绘后保留折叠状态")
	_assert_true(tree_structure.get_selected() != null, "行为树重绘后保留选中行")

	# 会话切换：开始新会话要清掉上一次的数据，结束时只改状态、不销毁面板。
	panel.on_session_stopped()
	_assert_true(label.text.contains("已结束"), "会话结束后状态栏提示已结束")
	panel.on_session_started()
	_assert_equal(panel.get("_instance_index"), -1, "新会话重置选中的实例")
	_assert_true((panel.get("_snapshot") as Dictionary).is_empty(), "新会话清空旧快照")
	_assert_true(label.text.contains("等待游戏数据"), "新会话提示等待数据")

	machine.queue_free()
	panel.queue_free()


func _check_debug_channel() -> void:
	# 编辑器侧的 _has_capture 拿到的是冒号前的名字，游戏侧拿到的是去掉前缀的指令名。
	_assert_true(ArborMindDebug.handles_capture("arbor_mind"), "捕获名匹配 arbor_mind")
	_assert_true(not ArborMindDebug.handles_capture("arbor_mind:snapshot"), "捕获名不含消息后缀")
	_assert_true(not ArborMindDebug.handles_capture("other"), "其它捕获名不归本插件")
	_assert_true(ArborMindDebug.is_command_message("command"), "指令消息名不带前缀")
	_assert_true(ArborMindDebug.is_command_message("arbor_mind:command"), "带前缀的指令名也接受")
	_assert_true(not ArborMindDebug.is_command_message("snapshot"), "快照不算指令消息")
	# 面板的「立即刷新」发的是 snapshot 指令，过去它落到未知指令分支，按钮看上去没反应。
	var refresh := ArborMindDebug.apply_command(root, {"op": "snapshot"})
	_assert_true(bool(refresh.get("ok", false)), "立即刷新指令被接受")
	_assert_equal(String(refresh.get("error", "")), "", "立即刷新不报错")


func _check_replay() -> void:
	var panel: Control = load("res://addons/arbor_mind/debug/arbor_mind_debug_panel.gd").new()
	root.add_child(panel)
	var snapshot := {
		"version": 1,
		"instances": [{
			"id": 11,
			"kind": "machine",
			"name": "Replay",
			"path": "/Replay",
			"active_path": "/Replay/B",
			"tree": {},
			"board_id": 0,
			"board": {},
		}],
		"problems": [],
		"rejections": [],
		"events": [],
		"watches": {},
		"breakpoints": [],
		"last_hit": "",
		"frames": [
			{"time": 1, "machines": {"11": "/Replay/A"}, "trees": {}},
			{"time": 2, "machines": {"11": "/Replay/B"}, "trees": {}},
		],
	}
	var typed_snapshot: Dictionary[String, Variant] = ArborMindDebug.typed(snapshot)
	panel.on_snapshot(typed_snapshot)
	panel.call("_on_replay_changed", 0.0)
	var replay_list: Array[Dictionary] = typed_snapshot["instances"]
	var instance: Dictionary[String, Variant] = panel.call("_replay_instance", replay_list[0])
	_assert_equal(String(instance.get("active_path", "")), "/Replay/A", "回放：按帧还原激活路径")
	panel.call("_on_replay_changed", 1.0)
	instance = panel.call("_replay_instance", replay_list[0])
	_assert_equal(String(instance.get("active_path", "")), "/Replay/B", "回放：拖到最右回到实时")

	# 回放状态机时要按帧重算每行的 active 标记，否则结构树颜色不跟着变。
	var tree: Dictionary[String, Variant] = ArborMindDebug.typed({
		"id": 1,
		"path": "/Replay",
		"active": false,
		"children": [
			{"id": 2, "path": "/Replay/A", "active": false, "children": []},
			{"id": 3, "path": "/Replay/B", "active": false, "children": []},
		],
	})
	panel.call("_apply_frame_active", tree, "/Replay/A")
	var children: Array[Dictionary] = []
	children.assign(tree.get("children", []))
	_assert_true(bool(children[0].get("active", false)), "回放：激活行的标记按帧还原")
	_assert_true(not bool(children[1].get("active", false)), "回放：未激活行的标记被清掉")
	panel.queue_free()


## 时间线必须能增量追加，否则每 100 毫秒重绘一次会把滚动位置拉回顶部。
func _check_timeline_follow() -> void:
	var panel: Control = load("res://addons/arbor_mind/debug/arbor_mind_debug_panel.gd").new()
	root.add_child(panel)
	var events: Array[Dictionary] = []
	for index in 30:
		events.append({"time": 1000 + index * 100, "kind": "转移", "text": "事件 %d" % index})
	var payload: Dictionary[String, Variant] = {
		"version": 1,
		"instances": [],
		"problems": [],
		"rejections": [],
		"events": events,
		"watches": {},
		"breakpoints": [],
		"last_hit": "",
		"frames": [],
	}
	panel.on_snapshot(payload)
	var timeline: Tree = panel.get("_timeline")
	_assert_true(timeline.hide_root, "时间线隐藏根行，折叠操作不会被重绘还原")
	_assert_equal(timeline.get_root().get_child_count(), 30, "时间线按事件条数建行")
	events.append({"time": 9999, "kind": "转移", "text": "新事件"})
	payload["events"] = events
	panel.on_snapshot(payload)
	_assert_equal(timeline.get_root().get_child_count(), 31, "新增事件后行数加一")
	_assert_equal(timeline.get_root().get_child(30).get_text(2), "新事件", "新事件追加在末尾")
	panel.queue_free()

func _check_breakpoints() -> void:
	ArborMindDebug.clear_breakpoints()
	_assert_true(not ArborMindDebug.is_breaking(), "没有断点时不做额外检查")

	var machine := StateMachine.new()
	machine.name = "BreakMachine"
	machine.auto_start = false
	var idle := ProbeState.new()
	idle.name = "Idle"
	idle.is_initial = true
	var attack := ProbeState.new()
	attack.name = "Attack"
	machine.add_child(idle)
	machine.add_child(attack)
	root.add_child(machine)
	machine.start()
	machine.set_debug_paused(false)

	ArborMindDebug.set_breakpoints([{"kind": "state", "target": "*Attack"}])
	_assert_true(ArborMindDebug.is_breaking(), "设置断点后进入命中状态")
	machine.request_transition(&"Attack")
	machine.flush_transitions()
	_assert_true(machine.is_debug_paused(), "命中状态断点后暂停状态机")
	machine.set_debug_paused(false)

	ArborMindDebug.set_breakpoints([{"kind": "state", "target": "/BreakMachine/Idle"}])
	machine.request_transition(&"Attack")
	machine.flush_transitions()
	_assert_true(not machine.is_debug_paused(), "路径不匹配时不暂停")

	ArborMindDebug.clear_breakpoints()
	_assert_true(not ArborMindDebug.is_breaking(), "清空断点后不再检查")

	var tree := BehaviorTree.new()
	tree.name = "BreakTree"
	tree.tick_rate = 0.0
	var action := ProbeAction.new()
	action.name = "HitMe"
	action.result = BTNode.Status.RUNNING
	tree.add_child(action)
	root.add_child(tree)
	tree.set_process(false)
	ArborMindDebug.set_breakpoints([{"kind": "node", "target": "*HitMe"}])
	tree.advance(0.1)
	_assert_true(tree.is_debug_paused(), "命中节点断点后暂停行为树")
	_assert_equal(action.runs, 1, "命中断点的那次 tick 仍然执行")

	ArborMindDebug.set_breakpoints([{"kind": "node", "target": "*NoSuchNode"}])
	tree.set_debug_paused(false)
	tree.advance(0.1)
	_assert_true(not tree.is_debug_paused(), "节点路径不匹配时不暂停")
	ArborMindDebug.clear_breakpoints()

	machine.queue_free()
	tree.queue_free()


func _check_pause_step_eval() -> void:
	var tree := BehaviorTree.new()
	tree.name = "StepTree"
	tree.tick_rate = 10.0
	var sequence := BTSequence.new()
	sequence.name = "Root"
	var condition := ProbeCondition.new()
	condition.name = "Always"
	var action := ProbeAction.new()
	action.name = "Act"
	action.result = BTNode.Status.RUNNING
	sequence.add_child(condition)
	sequence.add_child(action)
	tree.add_child(sequence)
	root.add_child(tree)
	tree.set_process(false)
	tree.get_blackboard().set_value("hp", 7)

	var ack := ArborMindDebug.apply_command(root, {
		"op": "set_paused",
		"instance_id": tree.get_instance_id(),
		"paused": true,
	})
	_assert_true(bool(ack.get("ok", false)), "暂停行为树返回成功")
	_assert_true(tree.is_debug_paused(), "暂停后行为树不再自动推进")

	ack = ArborMindDebug.apply_command(root, {"op": "step", "instance_id": tree.get_instance_id()})
	_assert_true(bool(ack.get("ok", false)), "单步返回成功")
	_assert_equal(action.runs, 1, "单步推进了一次 tick")
	ArborMindDebug.apply_command(root, {"op": "step", "instance_id": tree.get_instance_id()})
	_assert_equal(action.runs, 2, "再次单步推进第二次 tick")

	ack = ArborMindDebug.apply_command(root, {
		"op": "eval",
		"instance_id": tree.get_instance_id(),
		"code": "blackboard.get_value(\"hp\")",
	})
	_assert_true(bool(ack.get("ok", false)), "求值表达式返回成功")
	_assert_equal(ack.get("value"), 7, "求值读到黑板里的值")
	_assert_equal(String(ack.get("type", "")), "int", "求值结果带类型名")

	ack = ArborMindDebug.apply_command(root, {
		"op": "eval",
		"instance_id": tree.get_instance_id(),
		"code": "1 +",
	})
	_assert_true(not bool(ack.get("ok", true)), "语法错误返回失败")

	var machine := _build_machine()
	machine.auto_start = false
	root.add_child(machine)
	machine.set_blackboard(Blackboard.new())
	machine.start()

	ack = ArborMindDebug.apply_command(root, {
		"op": "step",
		"instance_id": machine.get_instance_id(),
	})
	_assert_true(bool(ack.get("ok", false)), "状态机单步返回成功")
	var idle := machine.get_active_leaf() as ProbeState
	_assert_equal(idle.tick_count, 1, "状态机单步触发一次 tick")

	ack = ArborMindDebug.apply_command(root, {
		"op": "eval",
		"instance_id": machine.get_instance_id(),
		"code": "leaf.state_id",
	})
	_assert_equal(String(ack.get("value")), "Idle", "求值能拿到当前叶子状态")

	ack = ArborMindDebug.apply_command(root, {
		"op": "set_paused",
		"instance_id": machine.get_instance_id(),
		"paused": true,
	})
	_assert_true(machine.is_debug_paused(), "暂停后状态机不再自动推进")

	tree.queue_free()
	machine.queue_free()


func _find_instance(
	snapshot: Dictionary[String, Variant],
	kind: String
) -> Dictionary[String, Variant]:
	var instances: Array[Dictionary] = []
	instances.assign(snapshot.get("instances", []))
	for index in instances.size():
		var instance: Dictionary[String, Variant] = instances[index]
		if String(instance.get("kind", "")) == kind:
			return instance
	return {}


func _build_machine() -> StateMachine:
	var machine := StateMachine.new()
	machine.name = "Player"
	machine.state_id = &"Player"
	var locomotion := StateMachine.new()
	locomotion.name = "Locomotion"
	locomotion.state_id = &"Locomotion"
	locomotion.is_initial = true
	locomotion.auto_start = false
	var idle := ProbeState.new()
	idle.name = "Idle"
	idle.state_id = &"Idle"
	idle.is_initial = true
	var move := ProbeState.new()
	move.name = "Move"
	move.state_id = &"Move"
	locomotion.add_child(idle)
	locomotion.add_child(move)
	var combat := StateMachine.new()
	combat.name = "Combat"
	combat.state_id = &"Combat"
	combat.auto_start = false
	var attack := ProbeState.new()
	attack.name = "Attack"
	attack.state_id = &"Attack"
	attack.is_initial = true
	combat.add_child(attack)
	machine.add_child(locomotion)
	machine.add_child(combat)
	return machine


func _assert_true(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
		print("PASS: " + message)
		return
	_failed += 1
	print("FAIL: " + message)


func _assert_equal(actual: Variant, expected: Variant, message: String) -> void:
	if actual == expected:
		_passed += 1
		print("PASS: " + message)
		return
	_failed += 1
	print("FAIL: %s（期望 %s，实际 %s）" % [message, expected, actual])


## 自检用的空状态，记录 [code]tick[/code] 次数。
class ProbeState extends SMState:
	## [code]tick[/code] 次数。
	var tick_count: int = 0


	func tick(_delta: float) -> void:
		tick_count += 1


## 自检用的条件节点，直接返回固定结果。
class ProbeCondition extends BTCondition:
	## 返回值。
	var value: bool = true


	func check() -> bool:
		return value


## 自检用的动作节点，直接返回固定结果。
class ProbeAction extends BTAction:
	## 返回值。
	var result: BTNode.Status = BTNode.Status.RUNNING

	## [code]tick[/code] 次数。
	var runs: int = 0


	func tick(_delta: float) -> BTNode.Status:
		runs += 1
		return result
