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


## 唯一的调试面板。[br]
## 面板跨会话复用：摘标签页或释放面板会让调试器的标签栏失去这一项，
## 表现为结束一次游戏后 ArborMind 标签页永久消失。
var _panel: Variant = null

## 面板当前绑定的会话编号。
var _session_id: int = -1


func _setup_session(session_id: int) -> void:
	var session := get_session(session_id)
	if session == null:
		return
	if _panel == null or not is_instance_valid(_panel):
		_panel = PANEL_SCRIPT.new()
		_panel.name = "ArborMind"
	_panel.session = session
	# 面板可能还挂在上一轮会话的标签容器里，先摘下来再加进新会话，
	# 否则 add_session_tab 会因为控件已经有父节点而失败。
	var holder: Node = (_panel as Control).get_parent()
	if holder != null:
		holder.remove_child(_panel)
	session.add_session_tab(_panel)
	session.stopped.connect(_on_session_stopped.bind(session_id))
	_session_id = session_id
	_panel.on_session_started()


func _has_capture(capture: String) -> bool:
	# 引擎传进来的是冒号前的名字（arbor_mind），不是完整消息名。
	return ArborMindDebug.handles_capture(capture)


func _capture(message: String, data: Array, session_id: int) -> bool:
	# 只把当前绑定会话的数据交给面板，上一次运行的迟到消息直接丢掉。
	if session_id != _session_id:
		return true
	var panel: Variant = _panel
	if panel == null or not is_instance_valid(panel):
		return true
	if data.is_empty() or not data[0] is Dictionary:
		return true
	if message == "arbor_mind:snapshot":
		panel.on_snapshot(data[0])
	elif message == "arbor_mind:ack":
		panel.on_ack(data[0])
	return true


func _on_session_stopped(session_id: int) -> void:
	if session_id != _session_id:
		return
	if _panel == null or not is_instance_valid(_panel):
		return
	_panel.on_session_stopped()
