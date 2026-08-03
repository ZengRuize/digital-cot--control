# i6B：Ton 价值学习与因果可辨识性

## 1. 阶段目标

i6B 不直接训练“最佳 Ton 分类器”，而是学习安全动作的状态—动作价值：

\[
(\mathbf{x}_k,N_Q)\rightarrow \widehat J(\mathbf{x}_k,N_Q)
\]

在线决策保持为：

\[
N_Q^*=\arg\min_{N_Q\in\mathcal C_{\rm safe}(\mathbf{x}_k)}
\widehat J(\mathbf{x}_k,N_Q)
\]

真实 RTL 继续负责事件产生、累加器、相位分配、OCP、minimum-off、dead-time 与合法脉冲锁存；AI 只选择下一次合法脉冲的 `ton_nq_cmd`。

## 2. 训练前新增科学门：因果可辨识性

当前 i6A 数据从负载事件发生前的冻结工作点生成状态特征，再对未来负载轨迹执行十个 Ton 反事实动作。未来 slew command 被正确排除在在线特征之外，但这可能导致同一个可观测状态对应不同的最优 Ton。

已发现的代表性现象位于 held-out `T080_020`：

- `R010` 状态的最优 Ton 主要为 `NQ=40`；
- 对应的 `R050/R100` 状态具有相同或仅有数值噪声差异的事件前特征，但最优 Ton 主要为 `NQ=36`；
- 因此，在事件前不观测 slew 的条件下，不存在能够同时复现全部 oracle 标签的确定性策略。

这不是模型容量不足，而是部分可观测性问题。若不先量化该问题，增加神经网络规模只会拟合训练集中的隐藏轨迹信息，不能形成可信的在线控制器。

## 3. 新增审计

运行：

```matlab
addpath('verification/ton_value_learning_i6b');
[report, validation] = run_ton_causal_identifiability_i6b();
```

输入：

- `results/ton_code_only_vivado_cosim_i6a/ton_decision_pairs.csv`
- `results/ton_code_only_vivado_cosim_i6a/ton_state_summary.csv`
- `results/ton_code_only_vivado_cosim_i6a/ton_policy_baselines.json`

输出：

- `results/ton_value_learning_i6b/ton_causal_alias_classes_i6b.csv`
- `results/ton_value_learning_i6b/ton_causal_identifiability_summary_i6b.json`
- `results/ton_value_learning_i6b/ton_causal_identifiability_validation_i6b.json`
- `results/ton_value_learning_i6b/TON_CAUSAL_IDENTIFIABILITY_REPORT_I6B.md`
- `results/ton_value_learning_i6b/ton_causal_identifiability_i6b.log`

审计按照冻结的 `205 count/A` 电流量化分辨率构造在线观测等价类。对每个等价类：

1. 求所有成员安全动作集合的交集；
2. 在公共安全动作中选择平均目标函数最小的 Ton；
3. 计算相对各成员 oracle 的不可约 regret；
4. 标记 oracle Ton 冲突和无公共安全动作的等价类。

若存在 oracle 冲突，科学状态为：

```text
IDENTIFIABILITY_LIMITED
```

执行状态仍可为 `PASS`，二者必须分开报告。

## 4. i6B 的下一数据定义

若因果可辨识性受限，下一步不修改 i6A 证据，而是建立 post-trigger 数据集：

1. 从同一冻结工作点恢复；
2. 在负载事件开始后保持基线 `NQ=46` 一个短观测窗口；
3. 仅使用事件发生后的因果测量构造特征；
4. 从下一次合法脉冲开始分叉十个候选 Ton；
5. 重新生成真实 Vivado/xsim 状态—动作价值与安全掩码。

首轮观测窗口建议扫描：

```text
0 / 4 / 8 / 16 logic ticks
```

对应 240 MHz 逻辑时钟下约：

```text
0 / 16.67 / 33.33 / 66.67 ns
```

新增特征只允许来自在线可测量信号，例如：

- `delta_Vout_error_counts`
- `delta_iave_counts`
- `diave_dt_counts_per_tick`
- `delta_phase_current_max`
- `delta_current_imbalance`
- 第一事件间隔或合法脉冲等待时间
- 当前 `Q_pattern` 与各相 Q age

禁止加入 `final_load_A`、未来 slew command、未来波形、posthoc safety 和 oracle Ton。

## 5. 训练模型顺序

只有在可辨识性门通过或明确量化不可约 regret 后才开始训练：

1. `M0`：正则化线性/二次状态—动作价值模型；
2. `M1`：物理 Ton 预测加残差学习；
3. `M2`：浅层树模型或小型 MLP；
4. 固定 46、方向固定、负载 LUT、物理选择器、robust min-max、nearest-neighbor 继续作为强制基线。

主评估指标：

- mean / median / p95 / worst regret；
- oracle agreement 与 top-2 agreement；
- 相对固定 46 的 benefit retention；
- 相对强确定性基线的增益；
- OOD regret；
- false-safe、空安全掩码和 fallback 次数。

任何 `false-safe > 0` 的模型不得进入 RTL 部署阶段。

## 6. i6B-0 冻结结果

MATLAB R2024b Update 1 的正式执行结果为：

```text
I6B_IDENTIFIABILITY_EXECUTION_STATUS=PASS
I6B_IDENTIFIABILITY_SCIENTIFIC_STATUS=IDENTIFIABILITY_LIMITED
I6B_IDENTIFIABILITY_VALIDATION=PASS
I6B_IDENTIFIABILITY_VALIDATION_CHECKS=14/14
I6A_PROTECTED_DIFF_COUNT=0
```

冻结数据得到 126 个受审状态、70 个观测等价类、28 个多状态冲突类和 84 个冲突状态。全部冲突类都有公共安全动作；没有公共安全动作的类数量为 0。具体数值以自动生成的 summary JSON 和科研报告为准。

T080_020 的实际结果是 R010 的 14 个状态全部以 `NQ=40` 为 oracle，而 R050/R100 各 14 个状态全部以 `NQ=36` 为 oracle。`L080_S0_B1...B4` 的公共安全集合都包含完整 10 码本，但 best common Ton 随相状态为 36 或 40，形成非零不可约 regret。

完整性清单使用以下命令生成并复验：

```powershell
pwsh -NoProfile -File .\verification\ton_value_learning_i6b\generate_i6b_sha256.ps1 -ProjectRoot (Resolve-Path '.').Path
pwsh -NoProfile -File .\verification\ton_value_learning_i6b\generate_i6b_sha256.ps1 -ProjectRoot (Resolve-Path '.').Path -Verify
```

调试期失败日志保存在 `results/ton_value_learning_i6b/logs/`，不会因最终 PASS 被删除；这些日志也进入规范 SHA256 清单。
