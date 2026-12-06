@tool
class_name BlackboardEntry
extends Resource


##
## 黑板里一个键的声明。
##
## 声明后黑板会按 [code]default_value[/code] 的类型校验写入，并在编辑器里给出重复键、类型不符等提示。[br]
## [code]default_value[/code] 为 null 表示该键不限制类型。
##


## 键名，支持用 / 分隔层级。
@export var key: String = ""

## 默认值，fill_defaults() 用它补齐缺失的键。[br]
## 类型即该键允许的类型，null 表示不限制。
@export var default_value: Variant = null

## 说明文字，只在检查器里展示，不参与运行。
@export_multiline var description: String = ""
