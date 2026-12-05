@tool
@icon("uid://dihv02evvesxv")
@abstract
class_name BTAction
extends BTNode


##
## 动作叶子基类。
##
## 定义角色要执行的具体任务：需要跨帧时返回 [code]RUNNING[/code]，完成时返回 [code]SUCCESS[/code] 或 [code]FAILURE[/code]。
##


## 覆写基类：默认保持运行，由子类在完成时给出结果。
func tick(_delta: float) -> BTNode.Status:
	return BTNode.Status.RUNNING
