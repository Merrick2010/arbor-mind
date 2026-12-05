@tool
@icon("uid://b5yf2f1nvyhy1")
class_name BTSelector
extends BTComposite


##
## 选择节点。
##
## 按顺序尝试子节点，任一成功即成功，全部失败才失败。[br]
## 关闭 [code]reactive[/code] 时是经典 Selector（记住失败到哪）。[br]
## 打开时每帧从头评估。
##


## 子节点成功即收尾。
func _stop_status() -> BTNode.Status:
	return BTNode.Status.SUCCESS


## 全部子节点失败时收尾。
func _completed_status() -> BTNode.Status:
	return BTNode.Status.FAILURE
