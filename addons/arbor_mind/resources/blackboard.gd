@icon("uid://isy8bsvouexu")
class_name Blackboard
extends Resource


##
## 状态机与行为树共用的数据容器。
##
## 键用 [code]/[/code] 分隔层级，常用写法如下：[br]
## [codeblock]
## board.set_value("player/hp", 10)
## if board.has_value("player/hp"):
##     print(board.get_value("player/hp"))  # 10
## [/codeblock]
##


## 底层数据，按嵌套字典组织。[br]
## 设计期可直接在检查器里增删键值，运行时改的是同一份数据。
@export var board_content: Dictionary[String, Variant] = {}


## 用一份初始数据创建黑板。[br]
## 参数为空表示空黑板。
func _init(initial_content: Dictionary[String, Variant] = {}) -> void:
	board_content = initial_content


## 写入一个值。[br]
## 路径上缺失的层级会自动创建。
func set_value(path: String, value: Variant) -> void:
	var keys := path.split("/", false)
	if keys.is_empty():
		push_error("Blackboard: 写入路径为空")
		return
	# 先逐层下钻并补齐缺失的字典，最后再写叶子键。
	var cursor: Dictionary = board_content
	for index in range(keys.size() - 1):
		var key := keys[index]
		if not cursor.has(key) or not cursor[key] is Dictionary:
			cursor[key] = {}
		cursor = cursor[key]
	cursor[keys[keys.size() - 1]] = value


## 读取一个值。[br]
## 路径不存在时返回 default_value。
func get_value(path: String, default_value: Variant = null) -> Variant:
	# 任意一层不是字典或缺少键，都视为路径不存在。
	var cursor: Variant = board_content
	for key in path.split("/", false):
		if not cursor is Dictionary or not (cursor as Dictionary).has(key):
			return default_value
		cursor = (cursor as Dictionary)[key]
	return cursor


## 判断路径是否存在。
func has_value(path: String) -> bool:
	var keys := path.split("/", false)
	if keys.is_empty():
		return false
	var cursor: Variant = board_content
	for key in keys:
		if not cursor is Dictionary or not (cursor as Dictionary).has(key):
			return false
		cursor = (cursor as Dictionary)[key]
	return true


## 删除一个值。[br]
## 路径不存在时静默返回。
func erase_value(path: String) -> void:
	var keys := path.split("/", false)
	if keys.is_empty():
		return
	var cursor: Dictionary = board_content
	for index in range(keys.size() - 1):
		var key := keys[index]
		if not cursor.has(key) or not cursor[key] is Dictionary:
			return
		cursor = cursor[key]
	cursor.erase(keys[keys.size() - 1])


## 清空全部数据。
func clear_all() -> void:
	board_content.clear()
