extends SceneTree


##
## 状态机无头自检。
##
## 构造两层状态机，逐条验证转移语义。[br]
## 运行：godot --headless --path . --script res://tests/fsm_selftest.gd
##


## 通过的断言数。
var _passed: int = 0

## 失败的断言数。
var _failed: int = 0

## 被拒绝的转移目标。
var _rejected: Array[StringName] = []


func _initialize() -> void:
	var machine := _build_machine()
	machine.auto_start = false
	root.add_child(machine)
	machine.set_process(false)
	machine.set_physics_process(false)
	machine.transition_rejected.connect(_on_rejected)
	_check_flow(machine)
	_check_guards(machine)
	_check_history()
	_check_parallel()
	print("---- %d passed, %d failed ----" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check_flow(machine: StateMachine) -> void:
	# 1. 启动：应落在第一层初始机的初始状态上。
	machine.start()
	_assert_equal(machine.get_active_path(), "/Player/Locomotion/Idle", "启动进入初始路径")
	var idle := machine.get_active_leaf() as ProbeState
	_assert_equal(idle.enter_count, 1, "初始状态只 enter 一次")
	idle.request_transition(&"Move")
	machine.flush_transitions()
	_assert_equal(machine.get_active_path(), "/Player/Locomotion/Move", "兄弟转移生效")
	_assert_equal(idle.exit_count, 1, "离开 Idle 触发 exit")
	var moving := machine.get_active_leaf() as ProbeState
	_assert_equal(moving.enter_count, 1, "Move 只 enter 一次")
	# 2. 跨机绝对路径：一次切换跨过 Locomotion 与 Combat 两台子机。
	moving.request_transition(&"/Combat/Attack")
	machine.flush_transitions()
	_assert_equal(machine.get_active_path(), "/Player/Combat/Attack", "绝对路径跨状态机")
	_assert_equal(moving.exit_count, 1, "离开 Move 触发 exit")
	# 2b. 绝对路径允许带根机名，可直接粘贴 get_state_path() 的结果。
	var attack := machine.get_active_leaf()
	attack.request_transition(&"/Player/Locomotion/Move")
	machine.flush_transitions()
	_assert_equal(machine.get_active_path(), "/Player/Locomotion/Move", "绝对路径可带根机名")
	# 3. 向上移交：Attack 交给 Combat，Combat 再交给根机，最终回到 Idle。
	machine.get_active_leaf().request_transition(&"^")
	machine.flush_transitions()
	_assert_equal(machine.get_active_path(), "/Player/Locomotion/Idle", "向上移交给父机")
	_assert_equal(idle.enter_count, 2, "回到 Idle 再次 enter")
	# 4. 无法解析的目标只发出拒绝信号，不改变当前状态。
	machine.request_transition(&"Nope")
	machine.flush_transitions()
	_assert_equal(machine.get_active_path(), "/Player/Locomotion/Idle", "未知目标不改变状态")
	_assert_equal(_rejected.size(), 1, "未知目标触发 transition_rejected")
	_assert_true(machine.is_in(&"/Locomotion"), "is_in 支持绝对路径")
	_assert_true(machine.is_in(&"Locomotion/Idle"), "is_in 支持相对路径")
	# 5. 链式 tick 与事件冒泡。
	machine.advance(0.016)
	_assert_equal(idle.tick_count, 1, "链式 tick 到达叶子")
	idle.consumed_event = &"ping"
	_assert_true(machine.send_event(&"ping"), "事件自下而上被叶子消费")


func _check_guards(machine: StateMachine) -> void:
	var board := Blackboard.new()
	board.set_value("allow", false)
	board.set_value("attack_ok", true)
	machine.set_blackboard(board)
	var combat: SMState = machine.get_child_state(&"Combat")
	combat.guard_expression = 'blackboard.get_value("allow", true)'
	var before := machine.get_active_path()
	_rejected.clear()
	machine.request_transition(&"/Combat/Attack")
	machine.flush_transitions()
	_assert_equal(machine.get_active_path(), before, "守卫未通过时不改变状态")
	_assert_equal(_rejected.size(), 1, "守卫未通过触发 transition_rejected")

	board.set_value("allow", true)
	board.set_value("attack_ok", false)
	var attack: SMState = combat.get_child_state(&"Attack")
	attack.guard_expression = 'blackboard.get_value("attack_ok", false)'
	_rejected.clear()
	machine.request_transition(&"/Combat/Attack")
	machine.flush_transitions()
	_assert_equal(machine.get_active_path(), before, "链路中任一守卫失败则整体不切换")
	_assert_equal(_rejected.size(), 1, "链路守卫失败只上报一次")

	board.set_value("attack_ok", true)
	machine.request_transition(&"/Combat/Attack")
	machine.flush_transitions()
	_assert_equal(machine.get_active_path(), "/Player/Combat/Attack", "守卫通过后正常转移")

	var small := StateMachine.new()
	small.name = "Small"
	small.auto_start = false
	_add_probe(small, &"First", true)
	var guarded := GuardedState.new()
	guarded.name = "Second"
	small.add_child(guarded)
	root.add_child(small)
	small.set_process(false)
	small.set_physics_process(false)
	small.transition_rejected.connect(_on_rejected)
	small.start()
	guarded.allow = false
	_rejected.clear()
	small.request_transition(&"Second")
	small.flush_transitions()
	_assert_equal(small.get_active_path(), "/Small/First", "can_enter 返回 false 时拒绝转移")
	guarded.allow = true
	small.request_transition(&"Second")
	small.flush_transitions()
	_assert_equal(small.get_active_path(), "/Small/Second", "can_enter 返回 true 时允许转移")
	small.queue_free()


func _check_history() -> void:
	var machine := _build_machine()
	machine.start()
	var locomotion: StateMachine = machine.get_child_state(&"Locomotion") as StateMachine
	_assert_equal(machine.get_active_path(), "/Player/Locomotion/Idle", "历史：起始进入初始子状态")
	machine.request_transition(&"/Locomotion/Move")
	machine.flush_transitions()
	machine.request_transition(&"/Combat/Attack")
	machine.flush_transitions()
	_assert_equal(machine.get_active_path(), "/Player/Combat/Attack", "历史：先切换到另一台子机")
	machine.request_transition(&"/Locomotion")
	machine.flush_transitions()
	_assert_equal(machine.get_active_path(), "/Player/Locomotion/Idle", "历史：默认不记忆，回到初始子状态")

	locomotion.history_mode = StateMachine.HistoryMode.SHALLOW
	machine.request_transition(&"/Locomotion/Move")
	machine.flush_transitions()
	machine.request_transition(&"/Combat/Attack")
	machine.flush_transitions()
	machine.request_transition(&"/Locomotion")
	machine.flush_transitions()
	_assert_equal(machine.get_active_path(), "/Player/Locomotion/Move", "历史：SHALLOW 恢复上次子状态")

	var deep := _build_machine()
	deep.start()
	var deep_locomotion: StateMachine = deep.get_child_state(&"Locomotion") as StateMachine
	deep_locomotion.history_mode = StateMachine.HistoryMode.DEEP
	deep.request_transition(&"/Locomotion/Air")
	deep.flush_transitions()
	deep.request_transition(&"/Combat/None")
	deep.flush_transitions()
	deep.request_transition(&"/Locomotion")
	deep.flush_transitions()
	_assert_equal(deep.get_active_path(), "/Player/Locomotion/Air", "历史：DEEP 恢复整条链")

	deep_locomotion.clear_history()
	deep.request_transition(&"/Combat/None")
	deep.flush_transitions()
	deep.request_transition(&"/Locomotion")
	deep.flush_transitions()
	_assert_equal(deep.get_active_path(), "/Player/Locomotion/Idle", "历史：清空后回到初始子状态")


func _check_parallel() -> void:
	var machine := StateMachine.new()
	machine.name = "Parallel"
	machine.auto_start = false
	machine.parallel = true
	machine.transition_rejected.connect(_on_rejected)

	var combat := StateMachine.new()
	combat.name = "Combat"
	var combat_idle := _add_probe(combat, &"Idle", true)
	_add_probe(combat, &"Attack", false)
	machine.add_child(combat)

	var defense := StateMachine.new()
	defense.name = "Defense"
	var guard := _add_probe(defense, &"Guard", true)
	_add_probe(defense, &"Dodge", false)
	machine.add_child(defense)

	machine.start()
	_assert_equal(
		machine.get_active_path(),
		"/Parallel/Combat/Idle|/Parallel/Defense/Guard",
		"并行：启动时所有区域同时激活"
	)
	_assert_equal(machine.get_active_states().size(), 2, "并行：两个区域都是激活状态")
	_assert_true(machine.is_in(&"/Combat/Attack") == false, "并行：is_in 不命中未激活状态")
	_assert_true(machine.is_in(&"/Defense"), "并行：is_in 命中区域路径")

	machine.advance(0.1)
	_assert_equal(combat_idle.tick_count, 1, "并行：区域一被驱动")
	_assert_equal(guard.tick_count, 1, "并行：区域二被驱动")

	machine.request_transition(&"Combat/Attack")
	machine.flush_transitions()
	_assert_equal(
		machine.get_active_path(),
		"/Parallel/Combat/Attack|/Parallel/Defense/Guard",
		"并行：区域内转移不影响其他区域"
	)

	_rejected.clear()
	machine.request_transition(&"Guard")
	machine.flush_transitions()
	_assert_equal(_rejected.size(), 1, "并行：单名不跨区域冒泡")

	var attack: SMState = combat.get_child_state(&"Attack")
	attack.request_transition(&"^")
	machine.flush_transitions()
	_assert_equal(
		machine.get_active_path(),
		"/Parallel/Combat/Idle|/Parallel/Defense/Guard",
		"并行：^ 只重置所在区域"
	)

	guard.consumed_event = &"ping"
	_assert_true(machine.send_event(&"ping"), "并行：事件广播到所有区域")
	_assert_true(machine.send_event(&"nobody") == false, "并行：无人消费时返回 false")

	machine.stop()
	_assert_equal(machine.get_active_path(), "", "并行：stop 清空所有区域")
	_assert_equal(machine.get_active_states().size(), 0, "并行：stop 后没有激活状态")


func _build_machine() -> StateMachine:
	var player_root := StateMachine.new()
	player_root.name = "Player"
	player_root.auto_start = false

	var locomotion := StateMachine.new()
	locomotion.name = "Locomotion"
	locomotion.is_initial = true
	_add_probe(locomotion, &"Idle", true)
	_add_probe(locomotion, &"Move", false)
	_add_probe(locomotion, &"Air", false)
	player_root.add_child(locomotion)

	var combat := StateMachine.new()
	combat.name = "Combat"
	_add_probe(combat, &"None", true)
	_add_probe(combat, &"Attack", false)
	player_root.add_child(combat)
	return player_root


func _add_probe(machine: StateMachine, state_name: StringName, initial: bool) -> ProbeState:
	var state := ProbeState.new()
	state.name = String(state_name)
	state.is_initial = initial
	machine.add_child(state)
	return state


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


func _on_rejected(target: StringName, message: String) -> void:
	_rejected.append(target)
	print("REJECT: %s (%s)" % [target, message])


##
## 探针状态：只记录 enter/exit/[code]tick[/code] 次数，用于断言切换语义。
##
##
## 用代码守卫的状态：allow 为 false 时拒绝任何进入。
##
class GuardedState extends SMState:
	## 是否允许进入。
	var allow: bool = true


	func can_enter(_from: SMState, _payload: Variant) -> bool:
		return allow


class ProbeState extends SMState:
	## 进入次数。
	var enter_count: int = 0

	## 退出次数。
	var exit_count: int = 0

	## 逻辑帧次数。
	var tick_count: int = 0

	## 会被本状态消费的事件名。
	var consumed_event: StringName = &""


	func enter(_from: SMState, _payload: Variant) -> void:
		enter_count += 1


	func exit(_to: SMState, _reason: StringName) -> void:
		exit_count += 1


	func tick(_delta: float) -> void:
		tick_count += 1


	func handle_event(event: StringName, _payload: Variant) -> bool:
		return event == consumed_event
