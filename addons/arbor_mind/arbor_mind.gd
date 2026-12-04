@tool
extends EditorPlugin


##
## ArborMind 编辑器插件入口。
##
## 负责注册编辑器侧能力：调试面板与检查器结构视图。
##


## 调试通道脚本。
const DEBUGGER_SCRIPT := preload("res://addons/arbor_mind/debug/arbor_mind_debugger_plugin.gd")

## 检查器结构视图脚本。
const INSPECTOR_SCRIPT := preload("res://addons/arbor_mind/editor/arbor_mind_inspector_plugin.gd")


## 调试通道实例。[br]
## 注册与注销都要用同一个对象。
var _debugger: EditorDebuggerPlugin = null

## 检查器插件实例。[br]
## 注册与注销都要用同一个对象。
var _inspector: EditorInspectorPlugin = null


func _enter_tree() -> void:
	_debugger = DEBUGGER_SCRIPT.new()
	add_debugger_plugin(_debugger)
	_inspector = INSPECTOR_SCRIPT.new()
	add_inspector_plugin(_inspector)


func _exit_tree() -> void:
	if _debugger != null:
		remove_debugger_plugin(_debugger)
		_debugger = null
	if _inspector != null:
		remove_inspector_plugin(_inspector)
		_inspector = null


func _enable_plugin() -> void:
	pass


func _disable_plugin() -> void:
	pass
