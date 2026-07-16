# 四相数字 COT：Verilog、纯 Simulink 与联合仿真

本项目把 8 相参考数字 COT（DCOT）逻辑转换为 4 相 RTL，并在保留 v0033 功率级、离散采样和切载工况的基础上，建立纯 Simulink 原生位真模型与 ModelSim RTL 联合仿真模型。

最终验收已通过：12,000 拍逻辑级比较为 12 路 0 mismatch / 0 unknown；2.05 ms 四相 Buck 闭环 A/B 在 `10→60→100→50→20 A` 工况下得到 0 个 Q 脉冲差异、0 个内部状态差异、0 mV Vout 差异。

完整证据见 [联合仿真验证报告](verification/VERIFICATION_REPORT_CN.md)。

当前稳定版本为 `v1.0.1`。Web 端研究安排可优先读取 [标准仓库首页](README.md)、[机器可读项目清单](PROJECT_MANIFEST.json) 和 [科研交接文档](docs/RESEARCH_HANDOFF_CN.md)；版本变化记录见 [CHANGELOG.md](CHANGELOG.md)。

`research/theory-validation-i1` 分支在不改变发布 RTL、最终闭环模型或
46/21 拍语义的前提下增加理论验证层。分类、单项入口和复现方法见
[理论验证说明](verification/theory/README_CN.md)；机器可读汇总与完整报告
分别位于 `results/theory_validation/theory_validation_summary.json` 和
`results/theory_validation/THEORY_VALIDATION_REPORT.md`。
本轮前六项理论关系 PASS；CCM FRF 已完整执行 40/40 点，但从
50 A、0.5 kHz 首点即不满足数据质量、置信区间收敛与幅值联合判据，
因此统一入口按证据标为 FAIL。该科研结论不影响最终完整回归 PASS。
40 个 FRF 单音工况均动态验证原始 8 拍启动复位：释放误差 0 ns，
释放后 reset 活跃样本数为 0。

`research/ccm-frf-diagnostics-i2` 分支在固定提交 `b5b3fc1` 的发布模型与
RTL 上新增 CCM FRF 诊断层，不改 46/21 拍语义、VREF、增益、阈值、OCP、
功率级参数或 2 ns 离散化。该套件将结果严格划分为 `PASS`、
`MODEL_FAIL`、`INCONCLUSIVE`，分列 acceptance-prefix 与 physical-model
上限，并执行 32/64/128 周期收敛、五档扰动幅值与频率码统计、静态局部
斜率及 M0/M1 模型比较。分类和复现入口见
[CCM FRF i2 说明](verification/ccm_frf_diagnostics_i2/README_CN.md)，最终
证据目录为 `results/ccm_frf_diagnostics_i2/`；历史 b5b3fc1 失败证据保持
不变。

i2 最终执行状态为 **PASS**，科学结论为
`MODEL_FAIL_AT_PRIMARY_ELIGIBLE_POINTS`。128 周期低频收敛点中 6/12 通过
固定数据质量门；幅值扫描 25/60 点质量合格，区域计数为 `LINEAR=0`、
`CROSS_CODE=2`、`STRONG_NONLINEAR=10`，全部 60 个工况中 48 个保持
`INCONCLUSIVE`。12 个主验收点中 M0 有 1 个 `MODEL_FAIL`，M1 的 12 点均为
`INCONCLUSIVE`；两模型 acceptance-prefix limit 均为 0 Hz，physical-model
limit 均未建立。当前证据不能把偏差唯一归因于频率码量化，因果状态为
`MISMATCH_REMAINS_WITH_CODE_QUANTIZATION_CONFOUNDING`。最终发布回归仍为
`FULL_REGRESSION_PASS=1`，原生/RTL 及闭环 A/B 差异均为 0。

## 最终模型入口

| 文件 | 用途 |
|---|---|
| `model/four_phase_dcot_native_bittrue.slx` | 最终纯 Simulink 原生位真四相 DCOT 闭环模型 |
| `model/four_phase_dcot_rtl_cosim.slx` | 最终实时 ModelSim RTL 四相 DCOT 闭环模型 |
| `model/four_phase_dcot_logic_native.slx` | 独立纯原生位真数字控制核 |
| `model/four_phase_dcot_logic_equiv.slx` | 原生控制核与 HDL Cosimulation 同模型逐拍对比 |
| `model/four_phase_dcot.slx` | 功率级改造基准，仅用于追溯，不是最终 A/B 入口 |

纯原生控制器完全由 Unit Delay、Switch、Sum、Gain、Compare、Saturation、Data Type Conversion 和逻辑块组成；未使用 MATLAB Function、Fcn、Interpreted MATLAB Function、MATLAB System 或 S-Function。

## 关键时序

| 项目 | 值 |
|---|---:|
| powergui / 最大功率步长 | 2 ns |
| ADC/ZOH | 40 ns |
| 电流 ADC 延迟 | 200 ns |
| 数字逻辑 | 240 MHz，4.166666666666667 ns |
| ModelSim 分辨率 | 1 fs |
| HDL 时钟整数周期 | 4,166,666 fs |
| HDL `TimingScaleFactor` | 0.99999984 |
| 启动复位 | 8 个逻辑拍 |

`TON_COUNT_MAX=44` 的注册链实际产生约 46 拍 Q 高，即 191.667 ns；`MIN_OFF_TICKS=20` 实际对应约 21 拍最短 Q 低，即 87.5 ns。原生模型复现的是这一 RTL 语义。

## 验证摘要

### 逻辑级

- ModelSim：12,000 拍，固定 seed `0x13579BDF`，0 error / 0 warning。
- CSV→原生回放：12 路总不一致数 0，未知值数 0。
- 同一 `.slx` 内真实 HDL Cosimulation：12 路总不一致数 0，X/Z 数量 0。

### 四相 Buck 闭环

| 负载 | Vout 均值 | 纹波 p-p | 相电流不平衡 |
|---:|---:|---:|---:|
| 10 A | 1.015773 V | 0.951 mV | 0.020 A |
| 60 A | 0.991553 V | 3.042 mV | 0.044 A |
| 100 A | 0.985974 V | 2.719 mV | 0.048 A |
| 50 A | 0.992864 V | 4.188 mV | 0.194 A |
| 20 A | 0.996952 V | 1.033 mV | 0.051 A |

- 切载验证区间 Vout：0.972103…1.016209 V。
- 最大加载下陷：39.186 mV。
- 最大卸载过冲：23.804 mV。
- ADC/延迟链后的最大相电流：34.688 A。
- 四相高低侧直通：未检测到。
- 原生与 RTL：Q、内部状态、Vout、相电流和全部闭环指标差值均为 0。

## 一键复现

环境：MATLAB/Simulink/HDL Verifier R2024b Update 1、ModelSim SE-64 10.6d。

在仓库根目录的 PowerShell 中执行：

```powershell
.\verification\run_full_regression.ps1
```

该命令依次执行：

1. ModelSim 12,000 拍 RTL 测试；
2. 纯原生模型 CSV 回放；
3. 同一模型内真实 HDL Cosimulation；
4. 原生/RTL 2.05 ms 闭环 A/B；
5. 最终模型静态审计；
6. SHA-256 清单生成。

成功时输出 `FULL_REGRESSION_PASS=1`。

## 单项命令

```powershell
.\sim\modelsim\run_equivalence.ps1

matlab -batch "addpath(fullfile(pwd,'verification')); compare_native_to_rtl_trace();"

matlab -batch "addpath(fullfile(pwd,'verification')); run_joint_cosim_equivalence();"

matlab -batch "addpath(fullfile(pwd,'verification')); run_closed_loop_ab();"

matlab -batch "addpath(fullfile(pwd,'verification')); audit_final_models();"
```

## 结果文件

- `results/rtl_equivalence_status.txt`
- `results/rtl_equivalence_trace.csv`
- `results/equivalence/equivalence_summary.json`
- `results/equivalence/joint_cosim_summary.json`
- `results/equivalence/closed_loop_native_metrics.json`
- `results/equivalence/closed_loop_rtl_metrics.json`
- `results/equivalence/closed_loop_ab_metrics.json`
- `results/equivalence/closed_loop_ab.png`
- `results/equivalence/model_audit_summary.json`
- `results/equivalence/SHA256SUMS.txt`

## 兼容性说明

`v1.0.1` 是 Web/GPT 入口文档补丁，模型和验证证据未变，验证基线为 `v1.0.0`。完整回归已在记录的 Windows 环境中通过；已提交的 HDL Verifier 生成文件含原工作区绝对路径，启动脚本也记录了本机 ModelSim 安装和许可证路径。克隆到其他目录或机器后，须先更新 `verification/generate_modelsim_cosim.m` 与 `verification/launch_modelsim_cosim_batch.m` 中的环境路径，重新生成 HDL Verifier 工件，再执行逻辑级联仿确认许可证、FLI 和版本兼容性。R2024b 会提示 ModelSim 10.6 为非当前认证版本，但记录环境实测 FLI 加载、共享内存握手、1 fs 分辨率、重新编译和完整闭环联合仿真均成功，日志为 0 error / 0 warning。
