# A1 smoke 失败证据：ModelOperatingPoint 模型签名不一致

- 阶段：A1 i4 新鲜重放 smoke
- 日期：2026-07-27
- 执行状态：`IMPLEMENTATION_FAIL`
- 已完成 case：0 / 4
- 首个错误：

```text
Simulink 无法加载初始工作点，因为模型
four_phase_dcot_supervisor_harness_i4
在工作点保存后发生了更改。
```

## 唯一根因

`state_action_base_states.csv` 的 `action_snapshot_path` 指向 i3 action
harness 保存的 `Simulink.op.ModelOperatingPoint`。A1 使用冻结 i4 supervisor
harness 的逐字节副本。二者模型结构和模型签名不同，因此
`ModelOperatingPoint` 不可跨模型加载。

## 处置

不修改或删除 i3/i4 证据，也不绕过 Simulink 的模型签名检查。A1 将保留旧
i3 snapshot 的路径与 SHA-256 作为来源追溯，同时用冻结 i4 supervisor
harness 从 0 仿真至每个 `snapshot_absolute_time_s`，生成新的内容寻址
snapshot。动作双重放和 disabled 对照均从该新 snapshot 开始。

受保护的 `model/**`、`rtl/**`、46/21 拍语义和 2 ns 时基未发生变化。
