@tool
extends EditorPlugin


##
## ArborMind 编辑器插件入口。
##
## 负责注册编辑器侧能力；目前只接入调试面板，场景编辑相关的可视化在后续版本接入。
##


## 调试通道脚本。
const DEBUGGER_SCRIPT := preload("res://addons/arbor_mind/debug/arbor_mind_debugger_plugin.gd")


## 调试通道实例；注册与注销都要用同一个对象。
var _debugger: EditorDebuggerPlugin = null


func _enter_tree() -> void:
	_debugger = DEBUGGER_SCRIPT.new()
	add_debugger_plugin(_debugger)


func _exit_tree() -> void:
	if _debugger == null:
		return
	remove_debugger_plugin(_debugger)
	_debugger = null


func _enable_plugin() -> void:
	pass


func _disable_plugin() -> void:
	pass
