extends Node2D


##
## 两层状态机演示。
##
## 树形为 Player{Locomotion{Idle, Move, Air}, Combat{None, Attack}}。[br]
## 覆盖兄弟转移、绝对路径与向上移交三种写法。
##


## 按键提示与当前状态路径。
var _hud: Label = null

## 代表玩家的方块。
var _player: ColorRect = null

## 根状态机，在 _ready 里用代码搭建。
var _machine: StateMachine = null

## 玩家在屏幕上的位置。
var _player_position := Vector2(80.0, 220.0)

## 最近一次状态切换的说明。
var _last_change: String = ""


func _ready() -> void:
	# 先搭好整棵树再入树，子状态在 _ready 里就能一次收集完成。
	_player = _create_player()
	_hud = _create_hud()
	_machine = _build_machine()
	_machine.state_changed.connect(_on_state_changed)
	add_child(_machine)


func _process(delta: float) -> void:
	_move_player(delta)
	_sync_visual()
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if _machine == null:
		return
	match key.physical_keycode:
		KEY_D, KEY_RIGHT:
			_machine.request_transition(&"/Locomotion/Move")
		KEY_A, KEY_LEFT:
			_machine.request_transition(&"/Locomotion/Idle")
		KEY_SPACE:
			_toggle_air()
		KEY_J:
			_machine.request_transition(&"/Combat/Attack")


func _toggle_air() -> void:
	# 只在 Locomotion 分支内切跳跃，攻击状态下按空格应被忽略。
	if not _machine.is_in(&"/Locomotion"):
		return
	var leaf := _machine.get_active_leaf()
	if leaf == null:
		return
	if leaf.get_state_id() == &"Air":
		leaf.request_transition(&"Idle")
	else:
		leaf.request_transition(&"Air")


func _move_player(delta: float) -> void:
	if _machine == null:
		return
	# 方块位移由激活状态决定，状态机本身不关心表现。
	var leaf := _machine.get_active_leaf()
	if leaf == null or leaf.get_state_id() != &"Move":
		return
	_player_position.x += 140.0 * delta
	if _player_position.x > 620.0:
		_player_position.x = 80.0


func _sync_visual() -> void:
	if _player == null or _machine == null:
		return
	_player.position = _player_position
	var leaf := _machine.get_active_leaf()
	var current := &"" if leaf == null else leaf.get_state_id()
	match current:
		&"Move":
			_player.color = Color(0.35, 0.8, 0.45)
		&"Air":
			_player.color = Color(0.35, 0.6, 0.95)
		&"Attack":
			_player.color = Color(0.9, 0.35, 0.35)
		_:
			_player.color = Color(0.75, 0.75, 0.75)


func _update_hud() -> void:
	if _hud == null or _machine == null:
		return
	var lines := PackedStringArray([
		"[A/D] Idle <-> Move    [Space] Jump/Land    [J] Attack",
		"active: %s" % _machine.get_active_path(),
		"last:   %s" % _last_change,
	])
	_hud.text = "\n".join(lines)


func _build_machine() -> StateMachine:
	var player_root := StateMachine.new()
	player_root.name = "Player"

	var locomotion := StateMachine.new()
	locomotion.name = "Locomotion"
	locomotion.is_initial = true
	_add_state(locomotion, &"Idle", true)
	_add_state(locomotion, &"Move", false)
	_add_state(locomotion, &"Air", false)
	player_root.add_child(locomotion)

	var combat := StateMachine.new()
	combat.name = "Combat"
	_add_state(combat, &"None", true)
	var attack := _add_state(combat, &"Attack", false)
	attack.auto_exit_after = 0.6
	attack.auto_exit_target = &"^"
	player_root.add_child(combat)

	return player_root


func _add_state(machine: StateMachine, state_name: StringName, initial: bool) -> DemoState:
	var state := DemoState.new()
	state.name = String(state_name)
	state.is_initial = initial
	machine.add_child(state)
	return state


func _create_player() -> ColorRect:
	var player := ColorRect.new()
	player.name = "PlayerRect"
	player.size = Vector2(40.0, 40.0)
	player.position = _player_position
	player.color = Color(0.75, 0.75, 0.75)
	add_child(player)
	return player


func _create_hud() -> Label:
	var hud := Label.new()
	hud.name = "Hud"
	hud.position = Vector2(24.0, 24.0)
	hud.add_theme_font_size_override("font_size", 18)
	add_child(hud)
	return hud


func _on_state_changed(from: SMState, to: SMState, reason: StringName) -> void:
	var from_id := "null" if from == null else String(from.get_state_id())
	var to_id := "null" if to == null else String(to.get_state_id())
	_last_change = "%s -> %s (%s)" % [from_id, to_id, reason]
