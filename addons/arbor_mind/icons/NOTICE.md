# 图标来源

本目录的 `.svg` 图标取自 [beehave](https://github.com/bitbrain/beehave) 的
`addons/beehave/icons/`，按 MIT 协议使用：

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
