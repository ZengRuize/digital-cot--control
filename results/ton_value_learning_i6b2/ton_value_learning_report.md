# i6B-2 Safe Ton State–Action Value Learning 报告

生成时间（UTC）：2026-08-10T02:49:49.073Z

## 结论

- 执行状态：`PASS`
- 科学状态：`PARTIAL_HELDOUT_GAIN_NO_TRAIN_DOMINANCE`
- 最强学习模型：`M3_LINEAR_VALUE`
- false-safe：0；group/alias/future leakage：0/0/0
- OOD：0/16 tick 每个模型均对42个状态全部 `ABSTAIN_REQUIRED`
- 当前 trigger 仍为 `ORACLE_ALIGNED_DIAGNOSTIC`，没有证明可部署 detector。

## 基线与模型

正式比较包含 M0 oracle、M1 fixed46、冻结 B1–B5 规则基线、M3 linear value、M4 physics+residual 和 M5 small MLP。所有模型在推理时先读取 frozen safe_mask，只能在安全动作内最小化预测 J。

![窗口模型性能](figures/01_window_model_performance.png)

![全部模型](figures/02_all_models_test_regret.png)

## 0 tick 与16 tick

- 0 tick：TRAIN 选择 `M3_LINEAR_VALUE`；TEST mean regret=0.0236836589512；best rule TEST regret=0.0236836589512；差值=0。
- 16 tick：TRAIN 选择 `M3_LINEAR_VALUE`；TEST mean regret=0.0182900056051；best rule TEST regret=0.0258173298384；差值=-0.00752732423333。

仅按 TRAIN mean regret，0 tick 的 M3 略优于16 tick；held-out TEST 上16 tick M3更低。这是 post-trigger 信息可能提高泛化的证据，但不能使用 TEST 反向选择窗口，因此0和16仍同时保留。

## 学习模型比较

![学习模型](figures/03_learned_model_comparison.png)

M4 physics+residual 没有优于 M3；其物理代理在当前强离散、模式切换和安全截断数据上偏置较大。M5 小型 MLP 参数更多，但 TRAIN 动作选择显著退化，未证明复杂模型有收益。

![预测散点](figures/04_predicted_vs_true_objective.png)

![收益保留](figures/05_benefit_retention.png)

![一致率](figures/06_oracle_top2_agreement.png)

## 安全与 OOD

![OOD abstain](figures/07_ood_abstain.png)

OOD 全部 abstain 是安全闭包的正确结果，而不是强行输出 Ton 的模型失败。当前证据不允许把 OOD 标签用于训练或扩大 safe set。

## 模型解释与候选动作曲线

![重要性](figures/08_feature_importance.png)

![价值曲线](figures/09_candidate_value_curves.png)

![安全选择](figures/10_safe_set_action_selection.png)

价值学习保留整个 `candidate NQ -> Jhat` 曲线，并在图中同时标出 fixed46、oracle 与模型动作。这比直接训练 oracle Ton 分类器更适合反事实矩阵和安全动作枚举。

## 科学判断

- **通过**：数据接口、分组、泄漏、安全闭包、训练和 TEST/OOD 评估均完成。
- **部分正结果**：16-tick M3 在 held-out TEST 上优于 B5，mean regret 改善0.0075273。
- **未形成全面优势**：M3 在 TRAIN 上不如 B5，因此不能宣称学习法已经稳定优于确定性基线。
- **负结果**：M4 与 M5 没有优于 M3；保留全部结果，不重新定义 objective 或删样本。
- **未解决**：可部署 trigger detector、OOD 安全动作扩展、DCM 理想电荷模型差异。

## 门控与可复现性

- dataset pairs=3920；TRAIN safe pairs d0/d16=743/743。
- model count/window=10；metric rows=60；false-safe=0。
- TEST/OOD 未参与训练或超参数选择。
- `figures/01_window_model_performance.png`：0/16 tick模型与基线性能；来源：i6B-2 metrics + frozen baselines。
- `figures/02_all_models_test_regret.png`：全部模型TEST regret；来源：i6B-2 metrics。
- `figures/03_learned_model_comparison.png`：学习模型对比；来源：i6B-2 value models。
- `figures/04_predicted_vs_true_objective.png`：预测与真实objective散点图；来源：i6B-2 predictions。
- `figures/05_benefit_retention.png`：收益保留率；来源：i6B-2 metrics。
- `figures/06_oracle_top2_agreement.png`：Oracle与Top2一致率；来源：i6B-2 metrics。
- `figures/07_ood_abstain.png`：OOD abstain分布；来源：i6B-2 safety-constrained evaluation。
- `figures/08_feature_importance.png`：特征重要性；来源：i6B-2 fitted coefficients。
- `figures/09_candidate_value_curves.png`：候选Ton价值曲线；来源：i6B-2 predictions + fixed46/oracle baseline。
- `figures/10_safe_set_action_selection.png`：安全集合内动作选择；来源：i6B-2 safe selection。
