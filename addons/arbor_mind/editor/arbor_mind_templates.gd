@tool
class_name ArborMindTemplates
extends RefCounted


##
## 新建脚本模板的复制工具。
##
## 插件自带的模板放在 [code]addons/arbor_mind/script_templates[/code] 下，[br]
## 启用插件时把缺失的模板复制到项目的 [code]res://script_templates[/code]，供新建脚本对话框列出。
##


## 插件内模板源目录。
const SOURCE_ROOT: String = "res://addons/arbor_mind/script_templates"

## 项目的模板目录，也是 Godot 默认的模板搜索路径。
const TARGET_ROOT: String = "res://script_templates"


## 把 [param source_root] 下缺失的模板复制到 [param target_root]，返回新复制的文件数。[br]
## 按基类名分子目录，只复制 .gd 文件。[br]
## 同名文件已存在时不覆盖。
static func copy_missing(
	source_root: String = SOURCE_ROOT,
	target_root: String = TARGET_ROOT
) -> int:
	var source_abs := ProjectSettings.globalize_path(source_root)
	var target_abs := ProjectSettings.globalize_path(target_root)
	if not DirAccess.dir_exists_absolute(source_abs):
		return 0
	var copied := 0
	for base_type in DirAccess.get_directories_at(source_abs):
		var source_dir := source_abs.path_join(base_type)
		var target_dir := target_abs.path_join(base_type)
		for file_name in DirAccess.get_files_at(source_dir):
			if file_name.get_extension() != "gd":
				continue
			var target_file := target_dir.path_join(file_name)
			if FileAccess.file_exists(target_file):
				continue
			if DirAccess.make_dir_recursive_absolute(target_dir) != OK:
				continue
			if DirAccess.copy_absolute(source_dir.path_join(file_name), target_file) == OK:
				copied += 1
	return copied
