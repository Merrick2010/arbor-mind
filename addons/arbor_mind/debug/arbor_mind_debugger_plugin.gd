@tool
extends EditorDebuggerPlugin


##
## ArborMind 调试通道。
##
## 为每个调试会话挂一个面板，把游戏进程推来的快照转发过去，再把手上的指令送回游戏。
##


## 面板脚本。[br]
## 面板只在编辑器里存在，因此不注册为全局类。
const PANEL_SCRIPT := preload("res://addons/arbor_mind/debug/arbor_mind_debug_panel.gd")


## 会话编号到面板的映射。
var _panels: Dictionary = {}


func _setup_session(session_id: int) -> void:
	var session := get_session(session_id)
	if session == null:
		return
	var panel: Variant = PANEL_SCRIPT.new()
	panel.session = session
	panel.name = "ArborMind"
	session.add_session_tab(panel)
	session.stopped.connect(_on_session_stopped.bind(session_id))
	_panels[session_id] = panel


func _has_capture(capture: String) -> bool:
	# 引擎传进来的是冒号前的名字（arbor_mind），不是完整消息名。
	return ArborMindDebug.handles_capture(capture)


func _capture(message: String, data: Array, session_id: int) -> bool:
	var panel: Variant = _panels.get(session_id)
	if panel == null:
		return true
	if data.is_empty() or not data[0] is Dictionary:
		return true
	if message == "arbor_mind:snapshot":
		panel.on_snapshot(data[0])
	elif message == "arbor_mind:ack":
		panel.on_ack(data[0])
	return true


func _on_session_stopped(session_id: int) -> void:
	_panels.erase(session_id)
