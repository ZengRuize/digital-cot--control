# 四相数字 COT Buck Ton 仿真研究结果报告

生成时间（UTC）：2026-08-10T03:19:14.787Z

## 摘要

本报告汇总 i6A、i6B-0、i6B-1 的冻结事实，并加入少量真实 Vivado/xsim 代表性波形。已验证：动态 Ton 接口不改变原控制语义；事件前观测存在不可消除的混叠；16 tick 因果观测可减少冲突，但带来延迟代价；0 tick 与16 tick均在 Pareto 前沿。当前数据集已经适合安全状态—动作价值学习，但触发仍是 `ORACLE_ALIGNED_DIAGNOSTIC`，不能宣称已部署。

## 1. 控制主线

![控制主线](figures/01_ton_control_concept.png)

固定 Ton 无法同时适配不同负载幅值和 slew：上阶跃形成电荷缺口与下冲，下阶跃形成能量过剩与过冲。动态 Ton 只改变下一次合法脉冲的宽度，原 COT 请求事件、四相轮转、minimum-off、dead-time 与 OCP 优先级保持不变。

## 2. 为什么选择 Ton

电感单脉冲伏秒与电流增量满足 `DeltaPsi=(Vin-Vout)Ton`、`DeltaIL≈(Vin-Vout)Ton/L`。因此 Ton 直接调节每个事件注入的能量，同时不必改变事件频率码 M、Vref、斜坡补偿、OCP 阈值、minimum-off 或直接 gate。离散码本可穷举，适合构建真实反事实矩阵和安全闭包。

![Ton码本](figures/03_ton_codebook_time_mapping.png)

不选择其他参数的原因：M 会改变事件节奏并耦合相位调度；Vref 会改变稳压目标；slope compensation 属于比较器稳定性结构；OCP/min-off 是安全边界，不应作为性能动作；直接 gate 会绕过相位和保护闭包。

## 3. i6A：动态接口、真实矩阵与安全闭包

![i6A总览](figures/02_i6a_results_overview.png)

i6A 完成 196 states × 10 Ton = 1960 个真实 Vivado/xsim pair；false-safe=0，最终回归 PASS。DCM 理想电荷模型仍保留历史科学失败 `DCM_IDEAL_CHARGE_MODEL_OUTSIDE_FROZEN_CRITERIA`，没有删除或改判据。

## 4. i6B-0：事件前可辨识性不足

事件前目标可写为 `J=J(x_pre,NQ,w_future)`。控制器只能观测 `x_pre`，而不同 slew 的 `w_future` 尚未进入测量，因此同一观测类可对应不同 oracle Ton。扩大网络不能恢复不可观测的信息。

![T080冲突](figures/04_t080_pretrigger_conflict.png)

![混叠统计](figures/05_i6b0_alias_statistics.png)

冻结审计得到 70 个观测类、28 个冲突类、84 个冲突状态，冲突 alias 加权不可约 regret=0.0150075115796。

## 5. i6B-1：Post-trigger 因果观测与 Pareto

![窗口比较](figures/06_post_trigger_window_comparison.png)

16 tick（66.6667 ns）时负载 slew 已开始反映到 Vout 误差、平均/相电流变化和 Q 事件中，因此观测类增加、冲突减少；但等待期间的电荷缺口和恢复损失计入 objective。

![Pareto](figures/07_observation_window_pareto.png)

0 tick 无延迟但混叠较高；16 tick 信息较多但有 delay penalty，因此二者都属于非支配解。

## 6. 16-tick 真实矩阵

![Objective矩阵](figures/08a_delayed_matrix_objective_heatmap.png)

![Safe mask](figures/08b_delayed_matrix_safe_mask.png)

![Oracle分布](figures/08c_oracle_ton_distribution.png)

矩阵完成 1960/1960，仿真总时间 84244.068 s；false-safe=0，shoot-through/min-off/dead-time/interface/XZ 违规均为0。

## 7. 真实代表性波形

![固定与最佳](figures/09a_waveform_fixed46_vs_best.png)

![0与16tick](figures/09b_waveform_0tick_vs_16tick.png)

![slew冲突](figures/09c_waveform_t080_slew_conflict.png)

以上 9 条波形是本阶段用冻结模型补充执行的真实 Vivado/xsim 联合仿真，不是示意波形。t0、tdecision、每相合法 latch 时刻、Q1-Q4、Ton 命令、Vout、负载与四相电流均来自 logsout。

## 8. 事件同步锁存与安全闭包

![锁存延迟](figures/10_decision_to_latch_distribution.png)

AI 输出不是 gate 命令。Ton 码在各相自己的合法 Q-low 边界锁存，decision-to-latch 的 min/median/max 为 0/2/48 ticks。

![安全闭包](figures/11_safety_closure_effect.png)

安全闭包先排除 OCP、峰值电流、minimum-off、dead-time、shoot-through、接口旁路和 X/Z 风险。模型只能在 `safe_set(x)` 中枚举；无安全动作时必须 `ABSTAIN_REQUIRED`。

## 9. 确定性基线与价值学习动机

![基线比较](figures/12_deterministic_baseline_comparison.png)

已有完整反事实动作矩阵，因此学习 `(x,NQ)->J` 比直接分类 oracle Ton 更自然。在线决策为 `NQ*=argmin_{NQ in safe_set(x)} Jhat(x,NQ)`，可保留候选动作排序、置信分析和规则/物理/学习模型比较。

## 10. 已验证事实、科学推断和未解决问题

- **已验证事实**：i6A/i6B-1 两个1960-pair矩阵均完成；d=0 等价 mismatch=0；false-safe=0；46/21拍、240 MHz、2 ns 保持冻结。
- **科学推断**：16 tick 的信息增益来自事件后真实响应开始可测，而不是读取 future command。
- **未解决**：deployable causal trigger detector 尚未完成；OOD 无安全动作仍全部 abstain；DCM 理想电荷模型历史 MODEL_FAIL 未解决；本报告生成时尚未给出 i6B-2 学习结果。

## 11. 数据来源与可复现性

- `figures/01_ton_control_concept.png`：固定 Ton、动态 Ton、观测、安全闭包与价值模型关系；来源：newly generated conceptual summary。
- `figures/02_i6a_results_overview.png`：i6A 结果总览；来源：i6A formal evidence。
- `figures/03_ton_codebook_time_mapping.png`：Ton codebook 与实际时间映射；来源：i6A/i6B-1 frozen config。
- `figures/04_t080_pretrigger_conflict.png`：T080_020 事件前可辨识性冲突；来源：i6A matrix + i6B-0 audit。
- `figures/05_i6b0_alias_statistics.png`：i6B-0 观测混叠统计；来源：i6B-0 formal identifiability audit。
- `figures/06_post_trigger_window_comparison.png`：0/4/8/16 tick 观测窗口比较；来源：i6B-1 identifiability audit。
- `figures/07_observation_window_pareto.png`：观测窗口 Pareto 前沿；来源：i6B-1 final Pareto evidence。
- `figures/08a_delayed_matrix_objective_heatmap.png`：16-tick objective 矩阵热力图；来源：i6B-1 delayed matrix。
- `figures/08b_delayed_matrix_safe_mask.png`：16-tick safe mask 热力图；来源：i6B-1 safety closure。
- `figures/08c_oracle_ton_distribution.png`：16-tick oracle Ton 分布；来源：i6B-1 delayed oracle。
- `figures/09a_waveform_fixed46_vs_best.png`：固定46与最佳Ton真实波形对比；来源：new real Vivado/xsim traces。
- `figures/09b_waveform_0tick_vs_16tick.png`：0 tick 与16 tick真实波形对比；来源：new real Vivado/xsim traces。
- `figures/09c_waveform_t080_slew_conflict.png`：T080_020 slew冲突真实波形；来源：new real Vivado/xsim traces + i6A oracle。
- `figures/10_decision_to_latch_distribution.png`：decision-to-latch延迟分布；来源：i6B-1 delayed matrix。
- `figures/11_safety_closure_effect.png`：安全闭包与abstain分布；来源：i6B-1 safety closure。
- `figures/12_deterministic_baseline_comparison.png`：16-tick确定性基线比较；来源：i6B-1 policy baselines。
