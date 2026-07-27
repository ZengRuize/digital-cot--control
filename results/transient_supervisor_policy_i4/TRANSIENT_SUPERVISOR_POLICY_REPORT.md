# 四相数字 DCOT 瞬态监督器与 AI 数据集验证 i4

## 最终状态

| 层级 | 状态 |
|---|---|
| execution_status | PASS |
| event_phase_causality_state | NOT_MATERIAL |
| deployable_trigger_state | MODEL_FAIL |
| action_token_library_state | PASS |
| state_action_matrix_state | MODEL_FAIL |
| baseline_policy_state | MODEL_FAIL |
| online_supervisor_state | MODEL_FAIL |
| ai_dataset_readiness_state | MODEL_FAIL |
| final_full_regression_state | PASS |

## 关键证据

- B：`NOT_MATERIAL`；匹配对 72，峰值效应 0.223113 mV，IAE 效应 1.04034%。
- C：检测器 `VOLTAGE_DERIV_CONFIRM`；miss=0，false-positive episodes=127，P95=4137.29 ns，max=4475 ns，deadline fraction=0.5。
- E：40 states / 400 pairs；safe labels=200，safety rejects=200，posthoc failures=20。
- G：20 snapshots / 160 cases；disabled exact equivalence=1，Q mismatch=0，max dVout=0 V，max dIphase=0 A；oracle/deployable gain difference=0 J / 0 mV。
- F：held-out policy beats B0=1；empty-safe-mask states=10；beating policies=B2_DIRECTION_LOAD_LUT, B3_D2_ANALYTIC。
- H：40 samples；split=16/4/20 samples、8/2/10 groups；leakage=0，OOD/fallback verified=1。
- 完整回归：FULL_REGRESSION_PASS=1，native/RTL mismatch=0，joint mismatch=0，A/B Q/internal mismatch=0/0，dVout=0 mV，dIphase=0 A，model mismatch=0。

## Exact action tokens

| token_id | action_type | nq_ticks | gamma_u | block | hold |
|---|---|---:|---:|---:|---:|
| T00_BASELINE | BASELINE | 46 | 1 | 0 | 0 |
| T01_UP_CONSERVATIVE | UP_GAMMA_NQ | 46 | 1.25 | 0 | 1 |
| T02_UP_BALANCED | UP_GAMMA_NQ | 46 | 1.5 | 0 | 2 |
| T03_UP_PEAK_PRIORITY | UP_GAMMA_NQ | 46 | 2 | 0 | 2 |
| T04_UP_EXTENDED_NQ | UP_GAMMA_NQ | 52 | 1.25 | 0 | 1 |
| T05_DOWN_CONSERVATIVE | DOWN_BLOCK_NQ | 28 | 1 | 0 | 4 |
| T06_DOWN_LIGHT_BLOCK | DOWN_BLOCK_NQ | 28 | 1 | 2 | 4 |
| T07_DOWN_PEAK_PRIORITY | DOWN_BLOCK_NQ | 28 | 1 | 4 | 2 |
| T08_DOWN_STRONG_BLOCK | DOWN_BLOCK_NQ | 28 | 1 | 4 | 4 |
| T09_FALLBACK | BASELINE | 46 | 1 | 0 | 0 |

## 第一处失败与未解决问题

- 第一处执行失败：无
- 第一处科学失败：C deployable trigger state=MODEL_FAIL
- Deployable trigger fails frozen acceptance: fp=127, P95=4137.29 ns, max=4475 ns, deadline fraction=0.5.
- State-action matrix has 20 posthoc safety failures.
- Policy evidence has 10 empty-safe-mask states.
- Online supervisor has 40 posthoc safety failures.
- AI dataset is published for research but is not training-ready.

## 冻结语义

- `TON_COUNT_MAX=44`，实际 Q 高保持 46 拍。
- `MIN_OFF_TICKS=20`，实际最短 Q 低保持 21 拍。
- powergui sample 与 maximum step 均保持 2 ns。
