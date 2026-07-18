# 四相数字 DCOT 切载事件、电荷与可达域验证 i3

## 结论

本套件执行状态为 `PASS`。电荷恒等式、operating-point 重放、D2 预测器、可达下界和动作原语均通过；事件初相独立作用仍为 `INCONCLUSIVE`，确定性触发器为 `MODEL_FAIL`。这些科研状态彼此独立，不能用执行 PASS 掩盖。

## 状态矩阵

| 状态 | 结果 |
|---|---|
| execution_status | `PASS` |
| charge_identity_state | `PASS` |
| operating_point_replay_state | `PASS` |
| event_phase_effect_state | `INCONCLUSIVE` |
| predictor_state | `PASS` |
| reachable_bound_state | `PASS` |
| trigger_state | `MODEL_FAIL` |
| action_primitive_state | `PASS` |
| final_full_regression_state | `PASS` |

## 冻结基线

- `TON_COUNT_MAX=44`，实际 Q 高严格保持 `46 ticks`；`MIN_OFF_TICKS=20`，实际最短 Q 低严格保持 `21 ticks`。
- powergui 和最大步长均为 `2 ns`。
- `model/rtl`、i1、i2 相对规定基线的差异数分别为 `0/0/0`。

## 关键证据

- A1 logging 等价：Q mismatch `0`，Vout 最大差 `0 mV`，相电流最大差 `0 A`。
- A2：`80` 个快照、`8/8` 个重放通过，重放 Vout/相电流最大差 `0 mV / 0 A`。
- B/C：`160/160` case 通过，完整因果时间线为 `1`；规范基线中 OCP case 为 `40`。
- D：`160/160` 恒等式通过；最大全窗/首峰误差为 `0.000687457584/0.000176364249 mV`。
- E/F：D2 峰值幅度与峰时均 `160/160` 通过，事件计数 零误差；D0/D2 MAE 为 `3.583448/0.729239 mV`，改善 `79.6498%`。
- G：`160/160` 满足固定容差下的 `physics_LB <= architecture_LB <= actual_peak`；最大原始 architecture excess 为 `0.297791 mV`。
- H：独立评估 `144` case，COMBINED 漏检 `0`、误触发 episode `26`、P95/最大延迟 `645.208333/695.833333 ns`，因此为 `MODEL_FAIL`。
- I：`20` 个基线门控 Q/Vout/相电流零差异；`150` 个动作中 `105` 个安全仿真通过、`45` 个前置拒绝，后验安全失败 `0`；`35` 个 Pareto 点，最大峰值改善 `19.061945 mV`。
- 最终完整回归（提交 `e6a2ecbc968b8b1e5140d40b449cf57ef74bf869`）：native/RTL mismatch `0`，联合仿真 unknown `0`，A/B Q/内部 mismatch `0/0`，Vout/相电流最大差 `0 mV / 0 A`，模型参数 mismatch `0`，`FULL_REGRESSION_PASS=1`。

## 第一处失败

- 执行失败：`NONE`。
- 科研判据首失败：`T020_080_R010_L020_S0_B3/COMBINED: latency=516.666667 ns fp=0 miss=0`。

## 尚未解决问题

- 事件初相效应仍为 INCONCLUSIVE：完整 D2 同时包含事件日程和功率物理，尚未独立隔离事件初相的因果贡献。
- 确定性 COMBINED 触发器为 MODEL_FAIL：26 个误触发 episode，P95 645.208333 ns、最大 695.833333 ns。
- 动作原语只使用 ORACLE load-command 做表征；现有证据不支持确定性在线部署。
- 50->100 A 规范基线在事件 sweep 中发生 OCP，因此对应动作候选保留为 REJECTED_BY_SAFETY，不报告为可部署改善。

## 动作原语适用边界

动作原语触发依据为 `ORACLE_LOAD_COMMAND_FOR_PRIMITIVE_CHARACTERIZATION`。由于确定性触发器未通过固定科研判据，`deterministic_deployment_supported=0`；本结果只能用于 AI 训练前的 oracle 原语表征，不能直接解释为在线确定性部署。

## 运行命令

```text
addpath('verification/transient_event_charge_i3'); run_transient_event_charge_i3('ForceRerun',false,'Resume',true);
addpath('verification/transient_event_charge_i3'); validate_action_primitives_i3('Smoke',false,'ForceRerun',false,'Resume',true);
pwsh -NoProfile -File .\verification\run_full_regression.ps1
pwsh -NoProfile -File .\verification\transient_event_charge_i3\generate_transient_i3_sha256.ps1
pwsh -NoProfile -File .\verification\transient_event_charge_i3\generate_transient_i3_sha256.ps1 -Verify
```

## 追溯与完整性

- generation model baseline: `b5b3fc1de290333fdf4ec69b58c2393a91b4f4a2`
- i2 evidence commit: `250850a9b45374a399371c41f46d411525c039d5`
- i3 start commit: `250850a9b45374a399371c41f46d411525c039d5`
- i3 evidence commit: `e6a2ecbc968b8b1e5140d40b449cf57ef74bf869`
- automation lifecycle: `DELETED`
- 规范文件由 `SHA256SUMS.txt` 绑定；`logs/`、smoke/debug 和旧内容哈希缓存不进入规范 SHA，但保留在非规范隔离清单中。
