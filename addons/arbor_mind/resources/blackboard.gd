@tool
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


## 键的声明表，用来做类型校验与补默认值。[br]
## 声明之后黑板会按 [code]default_value[/code] 的类型校验写入，并给编辑器提供提示。[br]
## 留空表示不启用校验。
@export var entries: Array[BlackboardEntry] = []

## 严格模式：开启后类型不符或未声明的键会被拒绝写入。[br]
## 开启时类型不符的写入会被拒绝，关闭时只发警告。
@export var strict: bool = true

## 底层数据，按嵌套字典组织。[br]
## 设计期可直接在检查器里增删键值，运行时改的是同一份数据。
@export var board_content: Dictionary[String, Variant] = {}


## 已经警告过的未声明键，避免每帧刷屏。
var _warned_keys: Dictionary[String, bool] = {}


## 用一份初始数据创建黑板。[br]
## 参数为空表示空黑板。
func _init(initial_content: Dictionary[String, Variant] = {}) -> void:
	board_content = initial_content


## 写入一个值。[br]
## 写入成功返回 [code]true[/code]，路径为空或被严格模式拒绝时返回 [code]false[/code]。[br]
## 路径上缺失的层级会自动创建。
func set_value(path: String, value: Variant) -> bool:
	var keys := path.split("/", false)
	if keys.is_empty():
		push_error("Blackboard: 写入路径为空")
		return false
	if not _check_write(path, value):
		return false
	# 先逐层下钻并补齐缺失的字典，最后再写叶子键。
	var cursor: Variant = board_content
	for index in range(keys.size() - 1):
		var key := keys[index]
		if not (cursor as Dictionary).has(key) or not (cursor as Dictionary)[key] is Dictionary:
			var nested: Dictionary[String, Variant] = {}
			(cursor as Dictionary)[key] = nested
		cursor = (cursor as Dictionary)[key]
	(cursor as Dictionary)[keys[keys.size() - 1]] = value
	return true


## 按路径读取一个值，缺失时返回默认值。[br]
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


## 删除一个值，路径不存在时什么也不做。[br]
## 路径不存在时静默返回。
func erase_value(path: String) -> void:
	var keys := path.split("/", false)
	if keys.is_empty():
		return
	var cursor: Variant = board_content
	for index in range(keys.size() - 1):
		var key := keys[index]
		if not (cursor as Dictionary).has(key) or not (cursor as Dictionary)[key] is Dictionary:
			return
		cursor = (cursor as Dictionary)[key]
	(cursor as Dictionary).erase(keys[keys.size() - 1])


## 清空全部数据。
func clear_all() -> void:
	board_content.clear()


## 查找某个键的声明。[br]
## 没声明时返回 null。
func find_entry(path: String) -> BlackboardEntry:
	for entry in entries:
		if entry != null and entry.key == path:
			return entry
	return null


## 把声明里缺失的默认值补进数据。[br]
## 已存在的键不会被覆盖。
func fill_defaults() -> void:
	for entry in entries:
		if entry == null or entry.key.is_empty():
			continue
		if entry.default_value == null:
			continue
		if has_value(entry.key):
			continue
		set_value(entry.key, entry.default_value)


## 检查声明表与现有数据是否一致，返回问题列表。
func validate() -> PackedStringArray:
	var problems := PackedStringArray()
	var seen: Dictionary[String, bool] = {}
	for entry in entries:
		if entry == null:
			problems.append("声明表里有空条目。")
			continue
		if entry.key.strip_edges().is_empty():
			problems.append("声明表里有键名为空的条目。")
			continue
		if seen.has(entry.key):
			problems.append("键 %s 被重复声明。" % entry.key)
		else:
			seen[entry.key] = true
		if entry.default_value == null:
			continue
		if not has_value(entry.key):
			continue
		var current: Variant = get_value(entry.key)
		if typeof(current) != typeof(entry.default_value):
			problems.append(
				"键 %s 期望 %s，实际是 %s。"
				% [
					entry.key,
					type_string(typeof(entry.default_value)),
					type_string(typeof(current)),
				]
			)
	return problems


## 读取整数，值不是整数时尝试转换，失败则返回默认值。
func get_int(path: String, default_value: int = 0) -> int:
	var value: Variant = get_value(path, default_value)
	if value is int:
		return value
	if value is float or value is bool:
		return int(value)
	return default_value


## 读取浮点数，值不是浮点数时尝试转换，失败则返回默认值。
func get_float(path: String, default_value: float = 0.0) -> float:
	var value: Variant = get_value(path, default_value)
	if value is float or value is int:
		return float(value)
	return default_value


## 读取布尔值，值不是布尔时按真假转换，失败则返回默认值。
func get_bool(path: String, default_value: bool = false) -> bool:
	var value: Variant = get_value(path, default_value)
	if value is bool:
		return value
	if value is int or value is float:
		return bool(value)
	return default_value


## 读取字符串，值不是字符串时转换，失败则返回默认值。
func get_string(path: String, default_value: String = "") -> String:
	var value: Variant = get_value(path, default_value)
	if value is String or value is StringName:
		return String(value)
	return default_value


## 读取二维向量，值类型不符时返回默认值。
func get_vector2(path: String, default_value: Vector2 = Vector2.ZERO) -> Vector2:
	var value: Variant = get_value(path, default_value)
	if value is Vector2:
		return value
	return default_value


## 按严格模式校验一次写入。[br]
## 返回 [code]false[/code] 表示这次写入应该被拒绝。
func _check_write(path: String, value: Variant) -> bool:
	var entry := find_entry(path)
	if entry == null:
		_warn_undeclared(path)
		return true
	if entry.default_value == null:
		return true
	if typeof(value) == typeof(entry.default_value):
		return true
	var detail := "期望 %s，实际 %s" % [
		type_string(typeof(entry.default_value)), type_string(typeof(value))
	]
	if strict:
		push_warning("Blackboard: 拒绝写入 %s：%s" % [path, detail])
		return false
	push_warning("Blackboard: %s 类型不符（%s），已放行" % [path, detail])
	return true


## 对没有声明的键只警告一次。[br]
## 声明表为空时不启用这项检查，未使用 schema 的项目不受影响。
func _warn_undeclared(path: String) -> void:
	if entries.is_empty():
		return
	if _warned_keys.has(path):
		return
	_warned_keys[path] = true
	push_warning("Blackboard: 键 %s 没有在 entries 里声明" % path)
