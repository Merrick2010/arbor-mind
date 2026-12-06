extends SceneTree


##
## 行为树无头自检。
##
## 覆盖组合、装饰、叶子、条件表达式与状态机集成，失败时以非 0 退出。[br]
## 运行：godot --headless --path . --script res://tests/bt_selftest.gd
##


## 通过的断言数量。
var _passed: int = 0

## 失败的断言数量。
var _failures: int = 0


func _initialize() -> void:
	_test_sequence()
	_test_sequence_memory()
	_test_reactive_sequence()
	_test_selector()
	_test_inverter()
	_test_repeater()
	_test_retry()
	_test_parallel()
	_test_condition_expression()
	_test_condition_override()
	_test_bt_state()
	_test_running_node()
	_test_sub_state_machine()
	_test_repeat_until()
	_test_while()
	_test_timeout()
	_test_do_once()
	_test_utility_selector()
	_test_abort()
	print("通过 %d 项，失败 %d 项" % [_passed, _failures])
	quit(1 if _failures > 0 else 0)


func _test_sequence() -> void:
	var tree := _new_tree()
	var sequence := BTSequence.new()
	var first := ProbeAction.new()
	var second := ProbeAction.new()
	sequence.add_child(first)
	sequence.add_child(second)
	tree.add_child(sequence)
	_attach(tree)
	_tick(tree)
	_expect("顺序节点全部成功", tree.get_last_status() == BTNode.Status.SUCCESS)
	_expect("顺序节点按序各执行一次", first.runs == 1 and second.runs == 1)


func _test_sequence_memory() -> void:
	var tree := _new_tree()
	var sequence := BTSequence.new()
	var guard := ProbeCondition.new()
	var action := ProbeAction.new()
	action.finish_after = 2
	sequence.add_child(guard)
	sequence.add_child(action)
	tree.add_child(sequence)
	_attach(tree)
	_tick(tree)
	_expect("顺序节点遇 RUNNING 返回运行中", tree.get_last_status() == BTNode.Status.RUNNING)
	_tick(tree)
	_expect("顺序节点续跑后成功", tree.get_last_status() == BTNode.Status.SUCCESS)
	_expect("非响应式不重复评估前置条件", guard.evaluations == 1)
	_expect("动作只被驱动两次", action.runs == 2)


func _test_reactive_sequence() -> void:
	var tree := _new_tree()
	var sequence := BTSequence.new()
	sequence.reactive = true
	var guard := ProbeCondition.new()
	var action := ProbeAction.new()
	action.finish_after = 2
	sequence.add_child(guard)
	sequence.add_child(action)
	tree.add_child(sequence)
	_attach(tree)
	_tick(tree)
	_tick(tree)
	_expect("响应式顺序节点最终成功", tree.get_last_status() == BTNode.Status.SUCCESS)
	_expect("响应式每帧重新评估前置条件", guard.evaluations == 2)


func _test_selector() -> void:
	var tree := _new_tree()
	var selector := BTSelector.new()
	var failed := ProbeAction.new()
	failed.result = BTNode.Status.FAILURE
	var succeeded := ProbeAction.new()
	var unused := ProbeAction.new()
	selector.add_child(failed)
	selector.add_child(succeeded)
	selector.add_child(unused)
	tree.add_child(selector)
	_attach(tree)
	_tick(tree)
	_expect("选择节点遇到成功即成功", tree.get_last_status() == BTNode.Status.SUCCESS)
	_expect("选择节点成功后不再尝试后续分支", unused.runs == 0)


func _test_inverter() -> void:
	var tree := _new_tree()
	var inverter := BTInverter.new()
	var guard := ProbeCondition.new()
	guard.value = false
	inverter.add_child(guard)
	tree.add_child(inverter)
	_attach(tree)
	_tick(tree)
	_expect("反相器把失败翻成成功", tree.get_last_status() == BTNode.Status.SUCCESS)


func _test_repeater() -> void:
	var tree := _new_tree()
	var repeater := BTRepeater.new()
	repeater.repeat_times = 2
	var action := ProbeAction.new()
	repeater.add_child(action)
	tree.add_child(repeater)
	_attach(tree)
	_tick(tree)
	_expect("重复器未达次数返回运行中", tree.get_last_status() == BTNode.Status.RUNNING)
	_tick(tree)
	_expect("重复器达到次数后成功", tree.get_last_status() == BTNode.Status.SUCCESS)
	_expect("重复器执行了两次子节点", action.runs == 2)


func _test_retry() -> void:
	var tree := _new_tree()
	var retry := BTRetry.new()
	retry.max_attempts = 2
	var action := ProbeAction.new()
	action.result = BTNode.Status.FAILURE
	retry.add_child(action)
	tree.add_child(retry)
	_attach(tree)
	_tick(tree)
	_expect("重试器首次失败返回运行中", tree.get_last_status() == BTNode.Status.RUNNING)
	_tick(tree)
	_expect("重试器达到上限后失败", tree.get_last_status() == BTNode.Status.FAILURE)
	_expect("重试器重跑了子节点", action.runs == 2)


func _test_parallel() -> void:
	var tree := _new_tree()
	var parallel := BTParallel.new()
	var first := ProbeAction.new()
	var second := ProbeAction.new()
	parallel.add_child(first)
	parallel.add_child(second)
	tree.add_child(parallel)
	_attach(tree)
	_tick(tree)
	_expect("并行节点全部成功后成功", tree.get_last_status() == BTNode.Status.SUCCESS)
	_expect("并行节点两路都执行", first.runs == 1 and second.runs == 1)


func _test_condition_expression() -> void:
	var tree := _new_tree()
	var condition := BTCondition.new()
	condition.expression = "blackboard.get_value(\"hp\", 0) > 0"
	tree.add_child(condition)
	_attach(tree)
	tree.get_blackboard().set_value("hp", 5)
	_tick(tree)
	_expect("表达式条件成立时成功", tree.get_last_status() == BTNode.Status.SUCCESS)
	tree.get_blackboard().set_value("hp", 0)
	_tick(tree)
	_expect("表达式条件不成立时失败", tree.get_last_status() == BTNode.Status.FAILURE)


func _test_condition_override() -> void:
	var tree := _new_tree()
	var condition := ProbeCondition.new()
	condition.value = true
	tree.add_child(condition)
	_attach(tree)
	_tick(tree)
	_expect("代码条件成立时成功", tree.get_last_status() == BTNode.Status.SUCCESS)
	_expect("代码条件被评估一次", condition.evaluations == 1)


func _test_bt_state() -> void:
	var machine := StateMachine.new()
	machine.name = "Machine"
	machine.auto_start = false
	var idle := BTState.new()
	idle.name = "Idle"
	idle.is_initial = true
	idle.success_target = &"Run"
	var idle_tree := _new_tree()
	idle_tree.add_child(ProbeAction.new())
	idle.add_child(idle_tree)
	var run := BTState.new()
	run.name = "Run"
	var run_tree := _new_tree()
	var running_action := ProbeAction.new()
	running_action.finish_after = 3
	run_tree.add_child(running_action)
	run.add_child(run_tree)
	machine.add_child(idle)
	machine.add_child(run)
	root.add_child(machine)
	machine.start()
	_expect("状态机进入初始的行为树状态", machine.get_active_state() == idle)
	machine.advance(0.1)
	_expect("行为树成功后发生转移", machine.get_active_state() == run)
	machine.advance(0.1)
	_expect("新状态的行为树正在运行", run_tree.get_last_status() == BTNode.Status.RUNNING)


func _test_running_node() -> void:
	var tree := _new_tree()
	var sequence := BTSequence.new()
	var action := ProbeAction.new()
	action.finish_after = 2
	sequence.add_child(action)
	tree.add_child(sequence)
	_attach(tree)
	_tick(tree, 1)
	_expect("运行中时能找到正在执行的节点", tree.find_running_node() == action)


func _test_sub_state_machine() -> void:
	var tree := _new_tree()
	var machine := StateMachine.new()
	machine.name = "Patrol"
	machine.auto_start = false
	var start := ProbeState.new()
	start.name = "Start"
	start.is_initial = true
	var done := ProbeState.new()
	done.name = "Done"
	machine.add_child(start)
	machine.add_child(done)
	var node := BTSubStateMachine.new()
	node.done_path = &"/Patrol/Done"
	node.add_child(machine)
	tree.add_child(node)
	_attach(tree)
	_tick(tree, 1)
	_expect("子状态机从初始状态开始", machine.get_active_state() == start)
	_expect("子状态机未完成时返回运行中", tree.get_last_status() == BTNode.Status.RUNNING)
	machine.request_transition(&"Done")
	machine.flush_transitions()
	_tick(tree, 1)
	_expect("到达完成路径返回成功", tree.get_last_status() == BTNode.Status.SUCCESS)


func _test_repeat_until() -> void:
	var tree := _new_tree()
	var repeat := BTRepeatUntil.new()
	repeat.expression = 'blackboard.get_value("done", false)'
	var action := ProbeSetAction.new()
	action.key = "done"
	action.value = true
	repeat.add_child(action)
	tree.add_child(repeat)
	_attach(tree)
	_tick(tree)
	_expect("重复直到：条件成立即结束", tree.get_last_status() == BTNode.Status.SUCCESS)
	_expect("重复直到：子节点只跑一次", action.runs == 1)

	var limited := _new_tree()
	var capped := BTRepeatUntil.new()
	capped.max_repeats = 3
	var always := ProbeAction.new()
	capped.add_child(always)
	limited.add_child(capped)
	_attach(limited)
	_tick(limited)
	_expect("重复直到：未到次数返回运行中", limited.get_last_status() == BTNode.Status.RUNNING)
	_tick(limited, 2)
	_expect("重复直到：到次数后成功", limited.get_last_status() == BTNode.Status.SUCCESS)
	_expect("重复直到：执行次数吻合", always.runs == 3)


func _test_while() -> void:
	var tree := _new_tree()
	tree.get_blackboard().set_value("keep", false)
	var loop := BTWhile.new()
	loop.expression = 'blackboard.get_value("keep", false)'
	var body := ProbeAction.new()
	loop.add_child(body)
	tree.add_child(loop)
	_attach(tree)
	_tick(tree)
	_expect("条件循环：条件不成立返回失败", tree.get_last_status() == BTNode.Status.FAILURE)
	_expect("条件循环：条件不成立不驱动子节点", body.runs == 0)

	tree.get_blackboard().set_value("keep", true)
	_tick(tree, 2)
	_expect("条件循环：条件成立一直运行中", tree.get_last_status() == BTNode.Status.RUNNING)
	_expect("条件循环：子节点每帧都被驱动", body.runs == 2)


func _test_timeout() -> void:
	var tree := _new_tree()
	var timeout := BTTimeout.new()
	timeout.timeout_seconds = 0.15
	var slow := ProbeAction.new()
	slow.finish_after = 100
	timeout.add_child(slow)
	tree.add_child(timeout)
	_attach(tree)
	_tick(tree, 2)
	_expect("超时器：超时返回失败", tree.get_last_status() == BTNode.Status.FAILURE)
	_expect("超时器：超时时中断子节点", slow.interrupts == 1)

	var lucky := _new_tree()
	var tolerant := BTTimeout.new()
	tolerant.timeout_seconds = 0.05
	tolerant.succeed_on_timeout = true
	var stuck := ProbeAction.new()
	stuck.finish_after = 100
	tolerant.add_child(stuck)
	lucky.add_child(tolerant)
	_attach(lucky)
	_tick(lucky)
	_expect("超时器：可配置超时成功", lucky.get_last_status() == BTNode.Status.SUCCESS)


func _test_do_once() -> void:
	var tree := _new_tree()
	var once := BTDoOnce.new()
	var action := ProbeAction.new()
	once.add_child(action)
	tree.add_child(once)
	_attach(tree)
	_tick(tree)
	_tick(tree)
	_expect("只做一次：重复 tick 仍成功", tree.get_last_status() == BTNode.Status.SUCCESS)
	_expect("只做一次：子节点只执行一次", action.runs == 1)
	once.restart()
	_tick(tree)
	_expect("只做一次：重启后可再执行", action.runs == 2)


func _test_abort() -> void:
	var tree := _new_tree()
	var sequence := BTSequence.new()
	sequence.reactive = true
	var guard := ProbeCondition.new()
	guard.value = true
	var work := ProbeAction.new()
	work.finish_after = 100
	var keeper := BTInverter.new()
	keeper.abort_mode = BTNode.AbortMode.SELF
	keeper.observer = guard
	keeper.add_child(work)
	sequence.add_child(keeper)
	tree.add_child(sequence)
	_attach(tree)
	_tick(tree)
	_expect("条件中止：观察条件成立时正常执行", work.runs == 1)
	guard.value = false
	_tick(tree)
	# 装饰器自身中止与父节点的收尾各中断一次，这里只关心确实被中断过。
	_expect("条件中止：观察条件失效后自己中止", work.interrupts >= 1)
	_expect("条件中止：中止后返回失败", tree.get_last_status() == BTNode.Status.FAILURE)

	var fallback_tree := _new_tree()
	var fallback_sequence := BTSequence.new()
	fallback_sequence.abort_mode = BTNode.AbortMode.SELF
	var inline_guard := ProbeCondition.new()
	inline_guard.value = true
	var fallback_work := ProbeAction.new()
	fallback_work.finish_after = 100
	fallback_sequence.add_child(inline_guard)
	fallback_sequence.add_child(fallback_work)
	fallback_tree.add_child(fallback_sequence)
	_attach(fallback_tree)
	_tick(fallback_tree)
	_expect("条件中止：观察者留空时回退到子树条件", fallback_work.runs == 1)
	inline_guard.value = false
	_tick(fallback_tree)
	_expect("条件中止：回退的观察者同样生效", fallback_work.interrupts >= 1)

	var lower_tree := _new_tree()
	var selector := BTSelector.new()
	selector.reactive = true
	selector.abort_mode = BTNode.AbortMode.LOWER_PRIORITY
	var first := ProbeAction.new()
	first.finish_after = 1
	first.result = BTNode.Status.FAILURE
	first.observer = ProbeCondition.new()
	var second := ProbeAction.new()
	second.finish_after = 100
	selector.add_child(first)
	selector.add_child(second)
	lower_tree.add_child(selector)
	_attach(lower_tree)
	_tick(lower_tree)
	_expect("条件中止：前序失败后执行后面的分支", selector.get_running_index() == 1)
	_tick(lower_tree)
	_expect("条件中止：前序条件成立时中断后面分支", second.interrupts == 1)


func _test_utility_selector() -> void:
	var tree := _new_tree()
	var selector := BTUtilitySelector.new()
	selector.score_interval = 0.0
	selector.min_score = 0.05
	selector.hysteresis = 0.1
	var weak := ProbeUtility.new()
	weak.value = 0.2
	var weak_action := ProbeAction.new()
	weak_action.finish_after = 100
	weak.add_child(weak_action)
	var strong := ProbeUtility.new()
	strong.value = 0.9
	var strong_action := ProbeAction.new()
	strong_action.finish_after = 100
	strong.add_child(strong_action)
	selector.add_child(weak)
	selector.add_child(strong)
	tree.add_child(selector)
	_attach(tree)
	_tick(tree)
	_expect("效用选择：选分数高的候选", selector.get_chosen_index() == 1)
	_expect("效用选择：低分候选不执行", weak_action.runs == 0)
	_expect("效用选择：高分候选被执行", strong_action.runs == 1)

	weak.value = 0.95
	strong.value = 0.2
	_tick(tree)
	_expect("效用选择：分数反转后切换", selector.get_chosen_index() == 0)
	_expect("效用选择：旧候选被中断", strong_action.interrupts == 1)
	_expect("效用选择：新候选开始执行", weak_action.runs == 1)

	var stuck := _new_tree()
	var picky := BTUtilitySelector.new()
	picky.score_interval = 0.0
	var barely := ProbeUtility.new()
	barely.value = 0.2
	var calm := ProbeUtility.new()
	calm.value = 0.25
	var calm_action := ProbeAction.new()
	calm_action.finish_after = 100
	calm.add_child(calm_action)
	picky.add_child(barely)
	picky.add_child(calm)
	stuck.add_child(picky)
	_attach(stuck)
	_tick(stuck)
	_tick(stuck)
	_expect("效用选择：分差小于滞后时不切换", picky.get_chosen_index() == 1)

	var idle := _new_tree()
	var chooser := BTUtilitySelector.new()
	chooser.score_interval = 0.0
	chooser.min_score = 0.5
	var quiet := ProbeUtility.new()
	quiet.value = 0.1
	var quiet_action := ProbeAction.new()
	quiet.add_child(quiet_action)
	chooser.add_child(quiet)
	idle.add_child(chooser)
	_attach(idle)
	_tick(idle)
	_expect("效用选择：全部低于门槛时失败", idle.get_last_status() == BTNode.Status.FAILURE)
	_expect("效用选择：低于门槛不执行子节点", quiet_action.runs == 0)

	var scored := _new_tree()
	scored.get_blackboard().set_value("aggr", 0.4)
	var expr := BTUtility.new()
	expr.expression = 'blackboard.get_value("aggr", 0.0)'
	expr.weight = 2.0
	scored.add_child(expr)
	_attach(scored)
	# 无头环境下 _ready 不会同步触发，先 tick 一次让根节点把树绑定到子节点。
	_tick(scored)
	_expect("效用候选：表达式乘以权重", is_equal_approx(expr.score(), 0.8))

	var broken := BTUtility.new()
	broken.expression = "1 +"
	_expect("效用候选：表达式错误时按 0 分", is_equal_approx(broken.score(), 0.0))


func _new_tree() -> BehaviorTree:
	var tree := BehaviorTree.new()
	tree.tick_rate = 0.0
	return tree


func _attach(tree: BehaviorTree) -> void:
	root.add_child(tree)


func _tick(tree: BehaviorTree, count: int = 1) -> void:
	for _index in range(count):
		tree.advance(0.1)


func _expect(name: String, passed: bool) -> void:
	if passed:
		_passed += 1
		print("通过：%s" % name)
		return
	_failures += 1
	print("失败：%s" % name)


class ProbeAction extends BTAction:
	## 本次要返回的结果。
	var result: BTNode.Status = BTNode.Status.SUCCESS

	## 需要跑几帧才给出结果。[br]
	## 0 表示第一次就返回。
	var finish_after: int = 0

	## 被驱动的次数。
	var runs: int = 0

	## 被中断的次数。
	var interrupts: int = 0


	func tick(_delta: float) -> BTNode.Status:
		runs += 1
		if finish_after > 0 and runs < finish_after:
			return BTNode.Status.RUNNING
		return result


	func interrupt() -> void:
		interrupts += 1


class ProbeCondition extends BTCondition:
	## 条件取值。
	var value: bool = true

	## 被评估的次数。
	var evaluations: int = 0


	func check() -> bool:
		evaluations += 1
		return value


class ProbeUtility extends BTUtility:
	## 代码打分时返回的分数。
	var value: float = 0.0


	func evaluate_score() -> float:
		return value


class ProbeSetAction extends BTAction:
	## 要写的黑板键。
	var key: String = ""

	## 要写入的值。
	var value: Variant = true

	## 被驱动的次数。
	var runs: int = 0


	func tick(_delta: float) -> BTNode.Status:
		runs += 1
		var board := get_blackboard()
		if board != null and not key.is_empty():
			board.set_value(key, value)
		return BTNode.Status.SUCCESS


## 自检用的空状态，只用来搭出一台最小的状态机。
class ProbeState extends SMState:
	pass
