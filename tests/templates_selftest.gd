extends SceneTree


##
## 新建脚本模板的无头自检。
##
## 校验六份模板文件齐全、能编译并实例化为对应基类的子类，[br]
## 并校验复制逻辑只补缺失的模板、不覆盖已有文件。
##


## 模板复制工具。
const TEMPLATES := preload("res://addons/arbor_mind/editor/arbor_mind_templates.gd")

## 插件内的模板源目录。
const SOURCE_ROOT: String = "res://addons/arbor_mind/script_templates"

## 自检用的临时目标目录。
const TEMP_ROOT: String = "user://template_selftest"

## 六个基类对应的模板相对路径。
const TEMPLATE_PATHS: Dictionary = {
	"SMState": "SMState/sm_state.gd",
	"BTNode": "BTNode/bt_node.gd",
	"BTAction": "BTAction/bt_action.gd",
	"BTCondition": "BTCondition/bt_condition.gd",
	"BTDecorator": "BTDecorator/bt_decorator.gd",
	"BTComposite": "BTComposite/bt_composite.gd",
}


## 已通过的断言数。
var _passed := 0

## 已失败的断言数。
var _failed := 0


func _initialize() -> void:
	_test_sources()
	_test_instances()
	_test_behaviors()
	_test_copy()
	print("---- 通过 %d 项，失败 %d 项 ----" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


## 六份模板文件都在插件内。
func _test_sources() -> void:
	print("[1] 模板文件齐全")
	_check(TEMPLATE_PATHS.size() == 6, "预期六份模板")
	for base_type in TEMPLATE_PATHS:
		var file_path: String = "%s/%s" % [SOURCE_ROOT, TEMPLATE_PATHS[base_type]]
		_check(FileAccess.file_exists(file_path), "存在模板 %s" % file_path)


## 每份模板都能加载并实例化为对应基类的子类。
func _test_instances() -> void:
	print("[2] 模板可编译并实例化")
	for base_type in TEMPLATE_PATHS:
		var file_path: String = "%s/%s" % [SOURCE_ROOT, TEMPLATE_PATHS[base_type]]
		var script := load(file_path) as GDScript
		_check(script != null, "模板可加载 %s" % file_path)
		if script == null:
			continue
		var instance := script.new() as Node
		_check(instance != null, "模板可实例化 %s" % file_path)
		if instance == null:
			continue
		_check(_matches_base(base_type, instance), "模板继承自 %s" % base_type)
		instance.free()


## 空模板的默认行为与基类一致。
func _test_behaviors() -> void:
	print("[3] 模板默认行为")
	var state := _make("SMState") as SMState
	_check(not state.handle_event(&"go", null), "状态模板默认不消费事件")
	state.free()
	var node := _make("BTNode") as BTNode
	_check(node.tick(0.1) == BTNode.Status.FAILURE, "行为树节点模板默认返回失败")
	node.free()
	var action := _make("BTAction") as BTAction
	_check(action.tick(0.1) == BTNode.Status.RUNNING, "动作模板默认返回运行中")
	action.free()
	var condition := _make("BTCondition") as BTCondition
	_check(not condition.check(), "条件模板默认不成立")
	_check(condition.tick(0.1) == BTNode.Status.FAILURE, "条件模板不成立时返回失败")
	condition.free()
	var decorator := _make("BTDecorator") as BTDecorator
	_check(decorator.tick(0.1) == BTNode.Status.FAILURE, "装饰模板没有子节点时返回失败")
	decorator.add_child(OkAction.new())
	_check(decorator.tick(0.1) == BTNode.Status.SUCCESS, "装饰模板透传子节点结果")
	decorator.free()
	var composite := _make("BTComposite") as BTComposite
	_check(composite.tick(0.1) == BTNode.Status.FAILURE, "组合模板没有子节点时返回失败")
	composite.add_child(OkAction.new())
	_check(composite.tick(0.1) == BTNode.Status.SUCCESS, "组合模板按首个子节点结果收尾")
	composite.free()


## 复制逻辑只补缺失的模板，不覆盖已有文件。
func _test_copy() -> void:
	print("[4] 模板复制")
	_remove_dir(TEMP_ROOT)
	var copied: int = TEMPLATES.copy_missing(SOURCE_ROOT, TEMP_ROOT)
	_check(copied == 6, "首次复制 6 份，实际 %d" % copied)
	for base_type in TEMPLATE_PATHS:
		var copied_path: String = "%s/%s" % [TEMP_ROOT, TEMPLATE_PATHS[base_type]]
		_check(FileAccess.file_exists(copied_path), "目标目录生成 %s" % base_type)
	_check(TEMPLATES.copy_missing(SOURCE_ROOT, TEMP_ROOT) == 0, "再次复制不重复写入")
	var edited_path: String = "%s/%s" % [TEMP_ROOT, TEMPLATE_PATHS["BTNode"]]
	var file := FileAccess.open(edited_path, FileAccess.WRITE)
	file.store_string("edited\n")
	file.close()
	TEMPLATES.copy_missing(SOURCE_ROOT, TEMP_ROOT)
	_check(FileAccess.get_file_as_string(edited_path) == "edited\n", "同名文件已存在时不覆盖")
	_check(TEMPLATES.copy_missing("res://does_not_exist", TEMP_ROOT) == 0, "源目录不存在时返回 0")
	_remove_dir(TEMP_ROOT)


## 按基类名加载对应模板脚本。
func _make(base_type: String) -> Variant:
	var file_path: String = "%s/%s" % [SOURCE_ROOT, TEMPLATE_PATHS[base_type]]
	var script := load(file_path) as GDScript
	return script.new()


## 判断实例是否属于指定基类的继承链。
func _matches_base(base_type: String, instance: Node) -> bool:
	match base_type:
		"SMState":
			return instance is SMState
		"BTNode":
			return instance is BTNode
		"BTAction":
			return instance is BTAction
		"BTCondition":
			return instance is BTCondition
		"BTDecorator":
			return instance is BTDecorator
		"BTComposite":
			return instance is BTComposite
	return false


## 删除自检用的临时目录；目录不存在时直接返回。
func _remove_dir(path: String) -> void:
	var abs_path := ProjectSettings.globalize_path(path)
	if not DirAccess.dir_exists_absolute(abs_path):
		return
	for child_dir in DirAccess.get_directories_at(abs_path):
		var sub_dir := abs_path.path_join(child_dir)
		for file_name in DirAccess.get_files_at(sub_dir):
			DirAccess.remove_absolute(sub_dir.path_join(file_name))
		DirAccess.remove_absolute(sub_dir)
	DirAccess.remove_absolute(abs_path)


## 记一次断言。
func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		print("  [失败] ", message)


##
## 自检用的动作节点，固定返回成功。
##
class OkAction extends BTAction:
	## 覆写基类：固定返回成功。
	func tick(_delta: float) -> BTNode.Status:
		return BTNode.Status.SUCCESS
