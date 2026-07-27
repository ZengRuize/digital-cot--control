# B 科学失败证据：REARM_CHECK 稳态资格过短

- 日期：2026-07-27
- 执行状态：`PASS`
- 科学状态：`MODEL_FAIL`
- 初始 `rearm_stable_s`：1 µs
- 选中候选：`CUSUM_STATEFUL`

```text
miss=0
pre_step_false_positive=0
wrong_direction=0
recovery_retrigger=2
P95_latency=430 ns
maximum_latency=466.667 ns
deadline_fraction=1
```

`DUAL_PATH_UP_DOWN` 在相同短资格下的 recovery retrigger 为 25。所有这些
FIRE 都发生在恢复窗口，说明 1 µs 连续“稳态”不足以把一次切载 episode
闭合。触发阈值没有从 evaluation 更新；修复仅延长 `REARM_CHECK` 连续
稳态资格，使恢复纹波不能开启第二个 episode。
