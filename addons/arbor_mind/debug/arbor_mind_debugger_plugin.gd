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

## 会话编号到会话对象的映射。[br]
## 会话结束后要凭它把标签页摘掉，只留面板指针不够用。
var _sessions: Dictionary = {}


func _setup_session(session_id: int) -> void:
	var session := get_session(session_id)
	if session == null:
		return
	# 同一个编号万一被复用，先把旧面板收掉，避免留下连不到进程的死标签页。
	_dispose_panel(session_id)
	var panel: Variant = PANEL_SCRIPT.new()
	panel.session = session
	panel.name = "ArborMind"
	session.add_session_tab(panel)
	session.stopped.connect(_on_session_stopped.bind(session_id))
	_panels[session_id] = panel
	_sessions[session_id] = session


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
	_dispose_panel(session_id)


## 摘掉面板的标签页并释放它。[br]
## 不这么做的话，第二次运行游戏时会留下上一次的死标签页，
## 它的 session 已经失效，看上去就像连不上进程、刷新也没反应。
func _dispose_panel(session_id: int) -> void:
	var panel: Variant = _panels.get(session_id)
	var session: Variant = _sessions.get(session_id)
	if panel != null and is_instance_valid(panel):
		if session != null and is_instance_valid(session):
			session.remove_session_tab(panel)
		panel.queue_free()
	_panels.erase(session_id)
	_sessions.erase(session_id)
