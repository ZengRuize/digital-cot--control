# I 阶段总入口 smoke 失败证据

## 首次 AggregateOnly smoke

- A0、A1、B、C、D 和 E smoke 聚合均完成。
- F 阶段发现不存在 `policy_baseline_results_smoke.csv`，按
  `AggregateOnly` 语义停止并报告：
  `No F result exists for AggregateOnly.`
- 未借用 full F 结果伪装 smoke，也未越过门控。
- 最终 i4 交付使用完整 A-H 聚合；该 smoke 缺件不影响 full 规范证据。
