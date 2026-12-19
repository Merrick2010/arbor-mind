@tool
extends BTCondition


##
## 自定义条件节点。
##
## 两种写法二选一：填写 [code]expression[/code] 用字符串表达式，或覆写 [method check] 用代码判断。
##


## 覆写基类：用代码判断条件。[br]
## 表达式为空时调用本方法，成立返回 true，否则返回 false。
func check() -> bool:
	return false
