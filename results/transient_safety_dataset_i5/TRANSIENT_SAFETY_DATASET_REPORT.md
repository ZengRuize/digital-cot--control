# 四相数字 DCOT i5 瞬态安全与数据集验证报告

## 结论

- execution_status：`PASS`
- ai_dataset_readiness_state：`PASS`
- final_full_regression_state：`PASS`
- 仅当 readiness=PASS 才建议 i6：`1`

## 提交与冻结基线

- 分支：`research/transient-safety-dataset-i5`
- 生成基线：`4e2888498bad15199b4b1e27ccc0e321d6e75002`
- i4 科学证据提交：`8dc7d69093f598814df5295e57176ddf2c5affa2`
- i4 最终提交：`4e2888498bad15199b4b1e27ccc0e321d6e75002`
- i5 科学提交：`5bf9774b03819b4baa1a8eb8f67017ce3b5048fe`
- i5 最终提交：`PENDING_FINAL_EVIDENCE_COMMIT`
- 冻结语义：TON_COUNT_MAX=44→Q 高 46 拍；MIN_OFF_TICKS=20→Q 低最短 21 拍；powergui/max step=2e-09/2e-09 s。

## 阶段状态

| 阶段 | 状态 |
|---|---|
| A0_protected_tree | PASS |
| A1_i4_fresh_replay | PASS |
| B_stateful_trigger | PASS |
| C_posthoc_root_cause | PASS |
| D_domain_partition | PASS |
| E_safety_closure | PASS |
| F_state_action_matrix | PASS |
| G_baseline_policy | PASS |
| H_online_supervisor | PASS |
| I_ai_dataset_readiness | PASS |
| final_full_regression | PASS |

## B：状态化触发器

- miss/fp/retrigger/wrong direction：0/0/0/0。
- P95/max latency：370.833/408.333 ns；deadline fraction=1。

## C–F：根因、域、mask 与扩展矩阵

- i4 state-action=20、online=40、总数=60：BASELINE_INHERITED=60，ACTION_INDUCED=0，ALIAS_ERROR=0，PREDICTOR_UNDERBOUND=0，IMPLEMENTATION_SEMANTICS=0。
- 域：controllable=126，abstain=0，OCP boundary=42。
- F：states=168，pairs=1680，safe/reject=756/924，switch-level=756，posthoc=0，false-safe=0，action-induced=0，implementation=0。
- E：unsafe recall=1，mask precision=1，coverage=1，conservative rejects=0。

## G：B0–B5 组级留出

| 策略 | held-out mean J | vs B0 mean gain |
|---|---:|---:|
| B0_FIXED_BASELINE | 1.93803466 | 0 |
| B1_FIXED_SAFE_TOKEN | 1.93803466 | 0 |
| B2_DIRECTION_LOAD_LUT | 1.48631972 | 0.451714944 |
| B3_D2_ANALYTIC | 1.20435548 | 0.733679177 |
| B4_ROBUST_MINMAX | 1.5012107 | 0.436823956 |
| B5_NEAREST_NEIGHBOR | 1.49626155 | 0.44177311 |

## H：在线 supervisor

- 策略：`B3_D2_ANALYTIC`；median/P10 retention=0.983565469/0.697791573。
- oracle/deployable gain=0.762919085/0.739897179 J；selection/trigger/projection/unreachable loss=0.029239908/-0.00621800142/0/72.4724331 J。
- implementation/action-induced/retrigger=0/0/0。

## I：训练就绪数据集

- decision/abstain/safety=126/42/1680 行。
- group leakage=0，exact-alias leakage=0，train OOD=0。
- false-safe/empty-mask/incomplete-safe-outcome=0/0/0；best-label/two-safe fraction=1/1。
- trigger/online-safety/fallback/regression gate=1/1/1/1。
- 主 decision 特征移除 FSM/accumulator/Q pattern；with_event_phase 仅作消融；安全数据保留 Q age 与 scheduler state。

## 完整回归

- FULL_REGRESSION_PASS=1；native mismatch/unknown=0/0；joint mismatch/unknown=0/0。
- A/B Q/internal=0/0；dVout=0 mV；dIphase=0 A；model audit mismatch=0。

## 运行命令

1. `audit_protected_tree_i5`
2. `validate_i4_fresh_replay_i5('Smoke',false)`
3. `validate_stateful_trigger_i5`
4. `validate_safety_closure_i5`
5. `validate_expanded_state_action_i5('Smoke',false,'ForceRerun',false)`
6. `validate_policy_baselines_i5('Smoke',false)`
7. `validate_online_supervisor_i5('Smoke',false,'ForceRerun',false)`
8. `pwsh -NoProfile -File .\verification\transient_safety_dataset_i5\run_final_full_regression_i5.ps1`
9. `build_training_ready_datasets_i5('Smoke',false)`
10. `finalize_transient_safety_dataset_i5`

## 首处失败与未解决问题

- 第一处执行失败：`无`。
- 第一处科学失败：`无`。
- 第一处已解决执行事件：`FINALIZER_SCALAR_STRUCT_EXPANSION`。
- 未解决：无

## 完整性

- 规范文件 73 个，见 `SHA256SUMS.txt`。
- 非规范条目 8 个，见 `NON_NORMATIVE_ARTIFACTS.txt`。
