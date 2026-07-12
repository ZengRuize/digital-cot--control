# 变更日志

本项目采用 [语义化版本](https://semver.org/lang/zh-CN/) 管理发布版本。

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

[1.0.0]: https://github.com/ZengRuize/digital-cot--control/releases/tag/v1.0.0
