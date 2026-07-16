# 变更日志

本项目采用 [语义化版本](https://semver.org/lang/zh-CN/) 管理发布版本。

## [未发布]

### research/ccm-frf-diagnostics-i2

- 基于提交 `b5b3fc1` 增加 CCM FRF i2 诊断套件，将结果严格区分为
  `PASS`、`MODEL_FAIL` 与 `INCONCLUSIVE`，数据质量失败不用于宣布模型失效。
- 增加 50/60/80/100 A、0.5/1/2 kHz 的 32/64/128 周期低频收敛诊断，
  同时使用命令负载和实测物理负载计算 FRF。
- 增加 0.25/0.5/1/2/4 A peak 扰动扫描、逐 S4 `u[k]`/`M[k]`、频率码
  占用率、事件间隔、THD、coherence、置信区间和响应比例性证据。
- 增加静态局部差分输出阻抗及 M0 固定 Km、M1 独立静态增量 Km 比较，
  分别报告 acceptance-prefix limit 与 physical-model limit。
- 最终执行 `PASS`，科学结论为 `MODEL_FAIL_AT_PRIMARY_ELIGIBLE_POINTS`：
  128 周期低频点质量合格 6/12，幅值扫描质量合格 25/60；主验收 M0 为
  `0/1/11`（PASS/MODEL_FAIL/INCONCLUSIVE），M1 为 `0/0/12`。
- M0/M1 acceptance-prefix limit 均为 0 Hz，physical-model limit 均未建立；
  当前因果证据为 `MISMATCH_REMAINS_WITH_CODE_QUANTIZATION_CONFOUNDING`，
  不把频率码量化或连续模型结构单独宣告为已证实根因。
- 最终 `FULL_REGRESSION_PASS=1`，12 路原生/RTL、联合仿真、闭环 Q/内部
  状态、Vout 与相电流差异继续为 0。
- 失败和资源保护日志保持可追溯；`model/`、`rtl/`、46/21 拍语义、
  功率级参数及 `VERSION=1.0.1` 保持不变。

### research/theory-validation-i1

- 在 `v1.0.1` 代码与 `v1.0.0` 模型证据基线上增加八项理论验证套件。
- 冻结 `TON_COUNT_MAX=44→实际 Q 高 46 拍` 与
  `MIN_OFF_TICKS=20→实际最短 Q 低 21 拍`，不改变发布控制语义。
- 增加常值 `u`、事件频率、四相槽位、累积面积、模式边界、DCM 电荷
  与 CCM FRF 的 CSV/JSON/MAT/PNG 证据及统一 Markdown 报告。
- 前六项理论验证 PASS；CCM FRF 完成 40/40 点后从 50 A、0.5 kHz
  首点即不满足联合科学判据，统一入口据实 FAIL，最终完整回归仍 PASS。
- FRF 40 个点逐点动态核验原始 8 拍启动复位，释放误差与释放后
  reset 活跃样本数均为 0。
- 研究结果独立存放在 `results/theory_validation/`；发布模型、RTL 和
  `VERSION=1.0.1` 保持不变。

## [1.0.1] - 2026-07-12

### 文档

- 新增 GitHub 标准 `README.md`，确保仓库首页和 Web 端 GPT 可直接发现科研入口。
- 同步机器可读项目版本、验证基线和跨机器复现约束。
- SHA-256 清单扩展为覆盖除清单自身外的全部 70 个发布文件。
- 模型、RTL 和验证结果未发生变化，继续沿用 `v1.0.0` 的完整回归证据。

## [1.0.0] - 2026-07-12

### 新增

- 将 8 相参考 DCOT Verilog 转换为 4 相可综合 RTL。
- 新增纯 Simulink 原生位真控制核，不使用 Function 或 S-Function。
- 新增 ModelSim HDL Cosimulation 生成、编译和启动链路。
- 新增纯原生闭环模型与实时 RTL 闭环联合仿真模型。
- 新增一键完整回归、静态模型审计和 SHA-256 清单。
- 新增机器可读项目清单和科研交接文档。

### 修复

- 恢复参考设计所需的五状态流水状态机。
- 统一原生与 RTL 控制器的 8 拍启动复位。
- 修复 240 MHz 周期在 HDL Verifier 中被截短的问题。
- 修复 HDL 输出定点类型、端口顺序和 OCP 监视口对齐。
- 修复闭环后处理在模型关闭后执行静态审计的问题。

### 验证

- ModelSim 12,000 拍定向/随机测试：0 error、0 warning。
- 12 路 RTL/原生逐拍比较：0 mismatch、0 unknown。
- 同一 `.slx` 内真实 HDL Cosimulation：0 mismatch、0 X/Z。
- `10→60→100→50→20 A` 闭环切载 A/B：Q、内部状态、Vout 和相电流差值均为 0。
- 最终完整回归：`FULL_REGRESSION_PASS=1`。

[1.0.0]: https://github.com/ZengRuize/digital-cot--control/tree/v1.0.0
[1.0.1]: https://github.com/ZengRuize/digital-cot--control/tree/v1.0.1
