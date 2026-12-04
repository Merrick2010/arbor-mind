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


	func tick(_delta: float) -> BTNode.Status:
		runs += 1
		if finish_after > 0 and runs < finish_after:
			return BTNode.Status.RUNNING
		return result


class ProbeCondition extends BTCondition:
	## 条件取值。
	var value: bool = true

	## 被评估的次数。
	var evaluations: int = 0


	func check() -> bool:
		evaluations += 1
		return value


## 自检用的空状态，只用来搭出一台最小的状态机。
class ProbeState extends SMState:
	pass
