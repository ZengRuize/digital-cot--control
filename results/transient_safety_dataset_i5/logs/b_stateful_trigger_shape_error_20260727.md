# B 首次执行失败：候选特征 `max` 形状调用

- 日期：2026-07-27
- 阶段：B 状态化触发器
- 类型：`IMPLEMENTATION_FAIL`
- 首个错误位置：
  `validate_stateful_trigger_i5.m` 原第 361 行

```text
max(value.iave_cycle(mask), value.u_cycle(mask), [], 2)
维度参数必须为正整数标量、由唯一正整数组成的向量或 'all'。
```

根因是 MATLAB 不支持把双输入逐元素 `max` 与维度参数同时使用。修复为
显式列拼接 `max([A, B], [], 2)`。本次失败发生在阈值标定开始前，没有
生成或覆盖科学 PASS 证据；`model/**`、`rtl/**`、i1–i4 证据、46/21 拍与
2 ns 时基均未更改。
