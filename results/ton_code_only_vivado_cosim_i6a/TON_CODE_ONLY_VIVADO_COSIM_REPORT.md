# 四相数字 DCOT Ton 拍数单输入 i6A 验证报告

生成时间（UTC）：2026-08-03T01:52:08.183Z

## 结论

- 执行状态：PASS
- AI readiness：PASS
- 首个执行失败：NONE
- 首个科学失败：DCM_IDEAL_CHARGE_MODEL_OUTSIDE_FROZEN_CRITERIA
- 保护语义：240 MHz、2 ns、Q 高 46 拍、Q 低最短 21 拍保持不变。

## Git 与工具链

- branch：`research/ton-code-only-vivado-cosim-i6a`
- base commit：`38d36a2ebe9d468a30531f18180d48c014ea3b8c`
- scientific evidence commit：`2cc69a0ed1f365eaa7a5be4f06a040d12457aa96`
- tracking branch：``
- remote HEAD：``
- Vivado：2023.1
- MATLAB：24.2.0.2740171 (R2024b) Update 1
- Simulink：24.2 (R2024b)
- HDL Verifier：24.2 (R2024b)
- COT60-100 参考提交：`e3ce34726ca5a03aef310f8313a7aca522889c1d`（`v1.0.0-cot60-100`）；仅按 `NQ=Ton+2` 映射。

## 阶段状态

| 阶段 | 状态 | 内容 |
|---|---|---|
| A0 | PASS | protected tree |
| A1 | PASS | Vivado toolchain |
| A2 | PASS | historical regression reproduction |
| B | PASS | dynamic Ton xsim unit |
| C | PASS | xsim disabled equivalence |
| D | PASS | Wizard/Cosim build |
| E | PASS | disabled closed-loop equivalence |
| F | PASS | CCM/DCM/BCM Ton theory |
| G-H | PASS | state catalog and real Vivado pair matrix |
| I | PASS | safety closure |
| J | PASS | deterministic baselines |
| K | PASS | dataset readiness |
| L | PASS | final regression and integrity |

## 关键证据

- disabled closed-loop：Q mismatch=0，internal mismatch=0，Vout 最大差=0 mV，相电流最大差=0 A。
- 控制参考一致性：模型=3932 counts，Vivado wrapper=3932 counts，在线误差特征=3932 counts。
- Ton 静态：执行=PASS，科学=MODEL_FAIL；CCM R²=0.99996842，DCM 电荷守恒失败点=0、理想电荷模型失败点=29，模式边界 bracket 通过=5/10。
- 状态/pair：196 状态、1960 个真实 Vivado pair；接口旁路=0，unknown=0。
- 安全闭包：false-safe=0，unsafe recall=1，precision=1，空安全掩码=0。
- 数据集：controllable=126，group leakage=0，alias leakage=0，train OOD=0。
- 最终回归：FULL_REGRESSION_PASS=1。
- 最终回归零差异：native/RTL mismatch=0，joint mismatch=0，AB Q/internal=0/0，Vout=0 mV，相电流=0 A。
- 规范仿真累计运行时间：静态新运行 0.000 s，状态-pair 61768.307 s。

## 科学解释

执行正确与连续解析模型正确分开判定。数据质量不通过的点不会用于宣布模型失效；CCM、DCM 理想电荷和模式边界分别保留自身 PASS/MODEL_FAIL/INCONCLUSIVE 结论。任何 MODEL_FAIL 均保留原始 CSV/JSON 证据，不通过修改 46/21 拍、增益或功率级来制造 PASS。

## 未解决问题

- DCM_IDEAL_CHARGE_MODEL_OUTSIDE_FROZEN_CRITERIA
