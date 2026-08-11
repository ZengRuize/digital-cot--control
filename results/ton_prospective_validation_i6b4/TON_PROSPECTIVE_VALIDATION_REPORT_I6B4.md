# i6B-4 预注册式独立负载转换族前瞻验证报告

- execution_status: `PASS`
- scientific_status: `INCONCLUSIVE`
- first_scientific_failure: `PRIMARY_FAMILY_HAS_NO_VALID_STATE`
- protocol_mutation_count: `0`

## 冻结 Protocol

历史 family `14` 个，候选 `3750` 个，正式 prospective family `6` 个。选择过程未读取模型预测、TEST 或 OOD 性能。

| family | direction | initial A | final A | amplitude A | slew A/us |
|---|---|---:|---:|---:|---:|
| PF01 | UP | 15.0 | 40.0 | 25.0 | 20.0 |
| PF02 | UP | 35.0 | 75.0 | 40.0 | 70.0 |
| PF03 | UP | 40.0 | 95.0 | 55.0 | 35.0 |
| PF04 | DOWN | 40.0 | 15.0 | 25.0 | 85.0 |
| PF05 | DOWN | 75.0 | 35.0 | 40.0 | 20.0 |
| PF06 | DOWN | 95.0 | 40.0 | 55.0 | 70.0 |

## Frozen Model

- P0 primary: `M3C_STATE_CENTERED_VALUE`
- training states/groups: `84/4`
- feature/hyperparameter/parameter SHA: `C430BB32CDB5B44FC9BBC3B5E7745A29982A71541E3AE1298E4835FB0DF6317E` / `92A2AC9D4195390F2289684422DBA748462E93ECA053EB3D361E869D6551A195` / `18C48394BE7465D86DBDBF1D762C0306DBEA756777AAF623D0F3101FCF1F8434`
- B5 frozen reference count: `84`
- prospective rows used for training: `0`

## 真实仿真矩阵

- states: `84`
- P0/P16/completed pairs: `840/840/1680`
- smoke pairs: `6`
- matrix elapsed: `49984.074 s`
- resume count / reused cases: `1/1023`


## Primary: P0 M3C vs P0 B5

| family | M3C regret | B5 regret | DeltaR | winner |
|---|---:|---:|---:|---|
| PF01 | 0 | 0.530498012 | -0.530498012 | M3C |
| PF02 | 0.567371336 | 0.42754979 | 0.139821546 | B5 |
| PF03 | nan | nan | nan | NO_VALID_STATE |
| PF04 | 0.300884269 | 0 | 0.300884269 | B5 |
| PF05 | 0.0315444081 | 0 | 0.0315444081 | B5 |
| PF06 | 0.0249444242 | 0.0135056161 | 0.0114388082 | B5 |

- family W/T/L: `1/0/4`
- overall DeltaR: `-0.00936179618`
- mean/median family DeltaR: `-0.00936179618` / `0.0315444081`
- best/worst family DeltaR: `-0.530498012` / `0.300884269`
- family bootstrap 95% CI: `[-0.284126144, 0.204246635]`
- P(mean DeltaR < 0): `0.512700`
- exact sign/binomial p: `0.968750`

## Secondary

- P16 M8 vs B5 mean DeltaR: `0.174996284`
- P0 M6 vs B5 mean DeltaR: `-0.0733590198`
- P0 M3C vs Fixed46 mean DeltaR: `-0.446759318`
- P0 M3C vs P16 M8 mean DeltaR: `-0.173561022`

## 安全与泄漏

- false-safe: `0`
- ABSTAIN states: `28`
- shoot-through/min-off/dead-time/interface/XZ: `0/0/0/0/0`
- group/alias/future/training leakage: `0/0/0/0`

| window | family | false-safe | shoot | min-off | dead-time | bypass | X/Z |
|---:|---|---:|---:|---:|---:|---:|---:|
| 0 | PF04 | 0 | 0 | 0 | 0 | 0 | 0 |
| 0 | PF05 | 0 | 0 | 0 | 0 | 0 | 0 |
| 0 | PF06 | 0 | 0 | 0 | 0 | 0 | 0 |
| 0 | PF01 | 0 | 0 | 0 | 0 | 0 | 0 |
| 0 | PF02 | 0 | 0 | 0 | 0 | 0 | 0 |
| 0 | PF03 | 0 | 0 | 0 | 0 | 0 | 0 |
| 16 | PF04 | 0 | 0 | 0 | 0 | 0 | 0 |
| 16 | PF05 | 0 | 0 | 0 | 0 | 0 | 0 |
| 16 | PF06 | 0 | 0 | 0 | 0 | 0 | 0 |
| 16 | PF01 | 0 | 0 | 0 | 0 | 0 | 0 |
| 16 | PF02 | 0 | 0 | 0 | 0 | 0 | 0 |
| 16 | PF03 | 0 | 0 | 0 | 0 | 0 | 0 |

## 预注册成功判据

- false_safe_zero: `true`
- all_six_families_have_valid_primary_states: `false`
- family_wins_at_least_4_of_6: `false`
- overall_m3c_mean_regret_lt_b5: `true`
- worst_family_delta_r_le_0p05: `false`
- all_leakage_zero: `true`
- protocol_mutation_zero: `true`

## 真实波形与图

真实波形组 `8`，PNG `19`。波形比较包含 Fixed46、B5、学习策略和 Oracle；动作重合在图例中合并标注。

波形组：PF01_P0, PF02_P0, PF02_P16, PF03_P0, PF04_P0, PF05_P0, PF05_P16, PF06_P0

## 最终完整回归

- FULL_REGRESSION_PASS: `1`
- run count this stage: `1`
- Q high/low: `46/21`
- native/RTL mismatch and X/Z: `0/0`
- joint cosim mismatch and X/Z: `0/0`
- closed-loop Q/internal mismatch: `0/0`
- Vout/phase-current max diff: `0.0 mV / 0.0 A`

## 本阶段证明了什么

按预注册 family 级判据，本阶段科学状态为 `INCONCLUSIVE`。只有该状态为 `PROSPECTIVE_GROUP_ROBUST_GAIN` 时，才声明学习策略在独立 transition families 上优于确定性 B5。

## 本阶段没有证明什么

本阶段不证明 deployable trigger、OOD 自动动作、器件失配鲁棒性或在线自适应；trigger 仍为 `ORACLE_ALIGNED_DIAGNOSTIC`，prospective 数据未参与训练或安全 UCB 重标定。

## 是否应继续扩大 AI

若预注册 family 级成功判据未全部满足，应停止增加模型复杂度，优先增加真正独立的 transition families 或解决可部署触发器；若全部满足，也应先做部署触发器与额外外部 family 复现，而不是直接扩大网络。
