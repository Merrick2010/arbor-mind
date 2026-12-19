@tool
extends BTAction


##
## 自定义动作节点。
##
## 在 [method tick] 里写动作逻辑。[br]
## 完成时返回 [code]SUCCESS[/code] 或 [code]FAILURE[/code]，跨帧时返回 [code]RUNNING[/code]。
##


## 覆写基类：执行动作。[br]
## 完成时返回 [code]SUCCESS[/code] 或 [code]FAILURE[/code]，需要跨帧时返回 [code]RUNNING[/code]。
func tick(_delta: float) -> BTNode.Status:
	return BTNode.Status.RUNNING
