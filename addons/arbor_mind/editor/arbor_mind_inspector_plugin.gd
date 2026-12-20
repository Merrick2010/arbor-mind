@tool
extends EditorInspectorPlugin


##
## 状态机与行为树的检查器插件。
##
## 在检查器顶部追加结构视图，选中行时把编辑器焦点切到对应节点。
##


## 结构视图脚本。
const ArborMindStructureView := preload(
	"res://addons/arbor_mind/editor/arbor_mind_structure_view.gd"
)


## 决定当前对象是否追加结构视图。
func _can_handle(object: Object) -> bool:
	return object is StateMachine or object is BehaviorTree


## 在属性列表之前插入结构视图。
func _parse_begin(object: Object) -> void:
	var view := ArborMindStructureView.new()
	view.setup(object as Node)
	view.node_selected.connect(_on_node_selected)
	add_custom_control(view)


## 结构视图选中节点时发出跳转请求。
func _on_node_selected(node: Node) -> void:
	if node == null:
		return
	# 选中回调里直接重建检查器会销毁正在执行的视图，延迟到本帧末尾再跳转。
	_focus_node.call_deferred(node)


## 延迟到事件分发结束再切换检查器，避免重建时释放控件。
func _focus_node(node: Node) -> void:
	if not is_instance_valid(node):
		return
	EditorInterface.edit_node(node)
