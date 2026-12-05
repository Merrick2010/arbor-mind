@tool
@icon("uid://b68dt1f7flm4a")
class_name BTSequence
extends BTComposite


##
## 顺序节点。
##
## 子节点依次成功才算成功，任一失败立即失败并重置续跑位置。[br]
## 关闭 [code]reactive[/code] 时是经典 Sequence（记住跑到哪）。[br]
## 打开时每帧从头评估。
##


## 子节点失败即收尾。
func _stop_status() -> BTNode.Status:
	return BTNode.Status.FAILURE


## 全部子节点成功时收尾。
func _completed_status() -> BTNode.Status:
	return BTNode.Status.SUCCESS
