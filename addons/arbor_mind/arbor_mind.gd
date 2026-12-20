@tool
extends EditorPlugin


##
## ArborMind 编辑器插件入口。
##
## 负责注册编辑器侧能力：调试面板与检查器结构视图。
##


## 调试通道插件脚本，随插件启用注册到编辑器。
const ArborMindDebuggerPlugin := preload(
	"res://addons/arbor_mind/debug/arbor_mind_debugger_plugin.gd"
)

## 检查器结构视图插件脚本，随插件启用注册到编辑器。
const ArborMindInspectorPlugin := preload(
	"res://addons/arbor_mind/editor/arbor_mind_inspector_plugin.gd"
)


## 调试通道实例。[br]
## 注册与注销都要用同一个对象。
var _debugger: EditorDebuggerPlugin = null

## 检查器插件实例。[br]
## 注册与注销都要用同一个对象。
var _inspector: EditorInspectorPlugin = null


func _enter_tree() -> void:
	ArborMindTemplates.copy_missing()
	_debugger = ArborMindDebuggerPlugin.new()
	add_debugger_plugin(_debugger)
	_inspector = ArborMindInspectorPlugin.new()
	add_inspector_plugin(_inspector)


func _exit_tree() -> void:
	if _debugger != null:
		remove_debugger_plugin(_debugger)
		_debugger = null
	if _inspector != null:
		remove_inspector_plugin(_inspector)
		_inspector = null


## 插件被启用时的回调，目前没有额外工作。
func _enable_plugin() -> void:
	pass


## 插件被禁用时的回调，目前没有额外工作。
func _disable_plugin() -> void:
	pass
