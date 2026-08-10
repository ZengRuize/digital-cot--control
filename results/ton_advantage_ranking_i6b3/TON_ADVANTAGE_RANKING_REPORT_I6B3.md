# i6B-3 安全约束 Ton 优势/排序学习与分组鲁棒验证报告

> 冻结基线：`8c180dc1e1172edbc035c54d349a750a5b80a265`。本阶段未运行 Vivado 1960-pair 矩阵，未修改 `model/`、`rtl/` 或旧证据。

## 执行与科学状态

- execution_status: `PASS`
- scientific_status: `HELDOUT_GAIN_WITHOUT_GROUP_ROBUSTNESS`
- first_scientific_failure: `TRAIN_GROUP_ROBUST_GAIN_NOT_PROVEN`
- FULL_REGRESSION_PASS: `1`（本阶段运行 1 次）
- 推理始终先应用冻结 `safe_mask`；空安全集合返回 `ABSTAIN_REQUIRED`。

## LOGO-CV（TRAIN transition_group）

| window | model | CV mean regret | CV std | worst-group | groups beat/lose B5 |
|---:|---|---:|---:|---:|---:|
| 0 | B5_NEAREST_NEIGHBOR_TON | 0.214179996 | 0.297281836 | 1.02284961 | 0/0 |
| 0 | M3A_ABSOLUTE_VALUE | 0.670234323 | 0.836789038 | 24.1548722 | 1/3 |
| 0 | M3B_FIXED46_ADVANTAGE | 0.670234323 | 0.836789038 | 24.1548722 | 1/3 |
| 0 | M3C_STATE_CENTERED_VALUE | 0.272089232 | 0.163867944 | 1.02284961 | 1/2 |
| 0 | M6_PAIRWISE_RANKING | 3.10822141 | 6.19804887 | 28.7261392 | 2/1 |
| 0 | M7_MARGIN_RANKING | 4.44925421 | 8.85738089 | 28.7261392 | 2/1 |
| 0 | M8_PHYSICS_ADVANTAGE_RESIDUAL | 0.288233949 | 0.184474497 | 0.534726587 | 1/3 |
| 16 | B5_NEAREST_NEIGHBOR_TON | 0.885703244 | 1.24720741 | 37.7222384 | 0/0 |
| 16 | M3A_ABSOLUTE_VALUE | 9.30363554 | 18.4351431 | 37.8632238 | 1/2 |
| 16 | M3B_FIXED46_ADVANTAGE | 9.30243346 | 18.4359464 | 37.8632238 | 1/2 |
| 16 | M3C_STATE_CENTERED_VALUE | 11.5626116 | 17.4751449 | 37.8632238 | 1/3 |
| 16 | M6_PAIRWISE_RANKING | 20.8153501 | 22.2533557 | 73.8265503 | 1/3 |
| 16 | M7_MARGIN_RANKING | 23.3232341 | 20.6523412 | 73.8265503 | 1/3 |
| 16 | M8_PHYSICS_ADVANTAGE_RESIDUAL | 7.35303501 | 14.4865244 | 37.8632238 | 1/3 |

## TEST_HELD_OUT 逐状态配对与 cluster bootstrap

| window | selected | B5 regret | selected regret | DeltaR | W/T/L | 95% CI | P(mean<0) |
|---:|---|---:|---:|---:|---:|---:|---:|
| 0 | M3C_STATE_CENTERED_VALUE | 0.023683659 | 0.0217449401 | -0.00193871881 | 28/0/14 | [-0.00361849196, -0.000267481701] | 0.988600 |
| 16 | M8_PHYSICS_ADVANTAGE_RESIDUAL | 0.0258173298 | 0.118561844 | 0.0927445138 | 6/9/27 | [0.0438274972, 0.138632363] | 0.000100 |

## 固定46拍基线与曲线图说明

候选 Ton 曲线图同时绘制真实 objective、fixed46（NQ=46）竖线和真实基线点、oracle、B5 与各学习策略选择。所有安全候选以实线/实心标记表示，unsafe 动作不参与策略选择。

## Physics + Residual

M4 旧绝对物理残差结果完整保留；M8 只学习相对 fixed46 的 physics advantage，再学习残差。模式条件结果见 `physics_residual_mode_analysis.csv`。若某模式样本不足，本报告不做因果归因。

Held-out 42 states 全部为 CCM，因此无法判断 physics bias 是否集中在 DCM/BCM；模式归因状态为 `INCONCLUSIVE_MODE_COVERAGE`。

## B5 最近邻泛化诊断

d0 LOGO 中 B5 距离-regret Pearson 相关约 0.963，支持局部记忆/跨 transition manifold 间隙；d16 LOGO 与两个 TEST 窗口相关很弱，因此结论仅为部分支持，不能推广为统一机制。

## 0 tick 与 16 tick

| window | selected | CV regret | B5 CV | TEST regret | B5 TEST | bootstrap 95% CI |
|---:|---|---:|---:|---:|---:|---:|
| 0 | M3C_STATE_CENTERED_VALUE | 0.272089232 | 0.214179996 | 0.0217449401 | 0.023683659 | [-0.00361849196, -0.000267481701] |
| 16 | M8_PHYSICS_ADVANTAGE_RESIDUAL | 7.35303501 | 0.885703244 | 0.118561844 | 0.0258173298 | [0.0438274972, 0.138632363] |

## 安全与泄漏

- false-safe: `0`
- OOD states/window: `42`，均无安全动作并 abstain。
- group/alias/future leakage: `0/0/0`

## 本阶段证明了什么

本阶段证明了在冻结反事实矩阵和冻结安全掩码下，绝对值、fixed46 advantage、state-centered、pairwise/margin ranking 与 physics-advantage 目标可在 transition-group LOGO 框架中进行无 false-safe 的可复现比较。是否优于 B5 仅按上述数值和 cluster bootstrap 判定。

## 本阶段没有证明什么

未证明可部署触发器、OOD 动作泛化、在线闭环收益或硬件实时实现；trigger 仍为 ORACLE_ALIGNED_DIAGNOSTIC。未通过 TEST/OOD 调参，也未重跑 Vivado 高成本矩阵。

## 下一阶段最合理科研动作

若 LOGO worst-group 与 bootstrap 均支持收益，再做独立新 transition family 的前瞻验证；否则优先增加独立 transition groups，而不是扩大网络或用 TEST 调参。
