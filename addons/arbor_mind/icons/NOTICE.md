# 图标来源

图标分两类：取自 beehave 的（沿用其配色与画面语言）与本项目手绘的。

## 一、取自 beehave

来源：<https://github.com/bitbrain/beehave> 的 `addons/beehave/icons/`，MIT 协议：

```
MIT License

Copyright (c) 2023 bitbrain
```

为与 ArborMind 的类一一对应，导入时重命名了文件：

| 原文件 | 本目录文件 | 对应类 |
|:--|:--|:--|
| `tree.svg` | `behavior_tree.svg` | `BehaviorTree` |
| `category_bt.svg` | `bt_node.svg` | `BTNode` |
| `category_composite.svg` | `bt_composite.svg` | `BTComposite` |
| `sequence.svg` | `bt_sequence.svg` | `BTSequence` |
| `selector.svg` | `bt_selector.svg` | `BTSelector` |
| `simple_parallel.svg` | `bt_parallel.svg` | `BTParallel` |
| `category_decorator.svg` | `bt_decorator.svg` | `BTDecorator` |
| `inverter.svg` | `bt_inverter.svg` | `BTInverter` |
| `failer.svg` | `bt_failer.svg` | `BTFailer` |
| `repeater.svg` | `bt_repeater.svg` | `BTRepeater` |
| `limiter.svg` | `bt_retry.svg` | `BTRetry`（限次数重试，取 limit 语义） |
| `cooldown.svg` | `bt_cooldown.svg` | `BTCooldown` |
| `action.svg` | `bt_action.svg` | `BTAction` |
| `condition.svg` | `bt_condition.svg` | `BTCondition` |
| `blackboard.svg` | `blackboard.svg` | `Blackboard` |

## 二、本项目手绘

beehave 没有状态机语义的图标，以下 4 个按同一套配色与圆角语言新画，
画布 18×18、`viewBox` 24×24：

| 文件 | 对应类 | 画面 |
|:--|:--|:--|
| `state_machine.svg` | `StateMachine` | 紫色圆角描边容器 + 两个相连的实心点 |
| `sm_state.svg` | `SMState` | 青色圆角方块 + 中心白点 |
| `bt_state.svg` | `BTState` | 青色圆角方块 + 白色三节点树 |
| `bt_sub_state_machine.svg` | `BTSubStateMachine` | 紫色圆角方块 + 白色“两状态相连”图形 |

配色沿用 beehave：紫 `#c689ff`（容器 / 树）、青 `#46c0e1`（状态 / 单个节点）。

## 本项目手绘

| 文件 | 用途 |
| --- | --- |
| `state_machine.svg` | 状态机容器 |
| `sm_state.svg` | 状态节点 |
| `bt_state.svg` | 用行为树驱动的状态 |
| `bt_sub_state_machine.svg` | 行为树里调用子状态机 |
| `bt_repeat_until.svg` | 重复直到 |
| `bt_while.svg` | 条件循环 |
| `bt_timeout.svg` | 超时器 |
| `bt_do_once.svg` | 只做一次 |
| `bt_utility.svg` | 效用候选 |
| `bt_utility_selector.svg` | 效用选择器 |
