# 四相 DCOT 科研交接与仓库索引

## 当前基线

版本：`v1.0.1`（模型与验证基线仍为 `v1.0.0`，本补丁新增 Web/GPT 仓库入口）

状态：完整回归通过，可作为后续四相数字 COT 研究的可复现基线。机器可读摘要位于 [PROJECT_MANIFEST.json](../PROJECT_MANIFEST.json)，详细仿真证据位于 [联合仿真验证报告](../verification/VERIFICATION_REPORT_CN.md)。

研究分支 `research/theory-validation-i1` 在该发布基线上增加了理论验证层，
不改变发布 RTL、最终闭环模型、控制参数或 46/21 拍语义。入口为
[`verification/theory/README_CN.md`](../verification/theory/README_CN.md)，
汇总报告与机器可读结果位于 `results/theory_validation/`。该分支的
PASS/FAIL 应按理论报告逐项解释，不能替代或反向修改 `v1.0.0` 发布基线。
当前结果为 Q 时序、事件频率、相位槽、累积面积、模式边界和 DCM 电荷
六项 PASS；CCM FRF 完成 40/40 点后科学判据 FAIL，第一失败位于
50 A、0.5 kHz。失败证据保留，最终发布完整回归仍为 PASS。
FRF 每点均从 `t=0` 运行并动态记录原始 8 拍启动复位；40/40 点
复位通过，最大释放时间误差 0 ns，释放后无 reset 再激活。

## 目录分类

| 目录 | 内容 | 后续科研用途 |
|---|---|---|
| `rtl/` | 四相 DCOT Verilog、联合仿真 wrapper 和 testbench | FPGA、形式验证、RTL 优化 |
| `model/` | 功率级、纯原生位真控制核、闭环模型和构建脚本 | 控制律、功率级和参数研究 |
| `sim/modelsim/` | ModelSim 编译和逐拍回归入口 | 独立 RTL 回归 |
| `verification/` | HDL Cosimulation、闭环 A/B、静态审计和完整回归 | 可复现实验与验收 |
| `results/equivalence/` | JSON、CSV、MAT、PNG 和 SHA-256 证据 | 数据分析、论文图表、结果追溯 |
| `verification/theory/` | 46/21 拍、事件频率、相位槽、面积、模式、电荷和 FRF 脚本 | 控制理论与模型适用范围 |
| `results/theory_validation/` | 理论验证 CSV/JSON/MAT/PNG、报告和独立 SHA-256 | 论文分析与失败证据追溯 |
| `docs/` | 科研交接与后续研究说明 | Web 端模型快速理解 |

## 权威入口

后续研究应优先读取以下文件，避免仅凭 `.slx` 文件名推断模型语义：

1. `README.md`：GitHub/Web/GPT 标准入口。
2. `PROJECT_MANIFEST.json`：结构化参数、工具链、结果和研究边界。
3. `verification/VERIFICATION_REPORT_CN.md`：完整验证方法和验收指标。
4. `model/init_four_phase_dcot.m`：功率级与离散采样参数。
5. `rtl/dcot_4phase_cosim_wrapper.v`：冻结的 RTL 参数和监视端口。
6. `verification/run_full_regression.ps1`：可复现完整回归入口。
7. `results/equivalence/SHA256SUMS.txt`：发布工件完整性清单。
8. `verification/theory/run_theory_validation_all.m`：研究理论套件入口。
9. `results/theory_validation/THEORY_VALIDATION_REPORT.md`：理论关系与适用边界。

最终闭环模型：

- 纯原生：`model/four_phase_dcot_native_bittrue.slx`
- RTL 联仿：`model/four_phase_dcot_rtl_cosim.slx`

`model/four_phase_dcot.slx` 是功率级改造基准，不应代替上述两个最终模型做 A/B 结论。

## 已证明的结论

- 12,000 拍、12 路数字逻辑逐拍等价，0 mismatch / 0 unknown。
- 同一 `.slx` 内真实 ModelSim HDL Cosimulation 等价。
- 相同四相 Buck 功率级下，原生与 RTL 的 Q、内部状态、Vout 和相电流完全一致。
- `10→60→100→50→20 A` 切载工况满足当前稳压、纹波、均流、峰值电流和无直通门槛。
- 纯原生控制核未使用 MATLAB Function、Fcn、MATLAB System 或 S-Function。

## 研究边界

- ModelSim 10.6d 已实测可用，但不属于 MathWorks R2024b 当前认证版本。
- MOSFET 体二极管和部分器件参数继承参考模型的理想化设置，当前结果不能直接代表效率或热性能。
- 35 A 峰值结果来自 40 ns ADC 与 200 ns 延迟链，不是无限带宽模拟电流峰值。
- `TON_COUNT_MAX=44` 的实际 Q 高为约 46 拍；最小关断参数 20 对应约 21 拍实际 Q 低。
- 当前结论覆盖既定 12 V / 1 V 和切载工况，不等价于全输入范围、全 PVT 或硬件实测结论。

## 建议的后续科研路线

### 优先级 A：模型可信度

1. 加入输入电容、封装寄生、非理想体二极管和器件开关损耗。
2. 记录电感原始模拟电流，量化 OCP 采样延迟导致的真实峰值。
3. 用实验板或 HIL 波形校准 DCR、ESR、死区和采样延迟。

### 优先级 B：控制鲁棒性

1. 扫描 Vin、负载、Cout、ESR、L、DCR 和温度变化。
2. 注入 ADC 噪声、量化误差、采样抖动和时钟偏差。
3. 研究需求累加器阈值、平均电流反馈和负载线之间的稳定性关系。
4. 分析极限环、轻载跳脉冲和四相均流动态。

### 优先级 C：硬件实现

1. 将 wrapper 端口冻结为 FPGA 顶层接口并加入约束文件。
2. 开展综合、时序收敛和资源占用分析。
3. 建立 FPGA-in-the-loop 或 HIL 自动回归。
4. 将实验数据以 CSV/MAT 形式加入 `results/hardware/`，并与仿真结果统一版本管理。

## 复现环境与迁移边界

当前完整回归在 `PROJECT_MANIFEST.json` 记录的 Windows、MATLAB/Simulink/HDL Verifier 和 ModelSim 环境中验证。已提交的 HDL Verifier 生成文件含原工作区绝对路径，联仿脚本还记录本机 ModelSim 安装与许可证路径，因此把仓库克隆到其他目录或机器后不能直接假定完整回归可运行。

迁移时先更新 `verification/generate_modelsim_cosim.m` 与 `verification/launch_modelsim_cosim_batch.m` 中的环境路径，重新生成 HDL Verifier 工件，并运行逻辑级联合仿真确认 FLI、许可证和版本兼容性；然后再执行完整回归。后续建议把仓库路径、ModelSim 路径和许可证路径参数化，作为独立补丁版本发布。

## 版本管理约定

采用语义化版本：

- `MAJOR`：控制架构、端口或数据格式发生不兼容变化。
- `MINOR`：新增可复现研究工况、模型保真度或验证能力。
- `PATCH`：不改变研究结论的缺陷修复、文档或脚本修正。

每个发布版本应同时更新：

1. `VERSION`
2. `CHANGELOG.md`
3. `PROJECT_MANIFEST.json`
4. 验证结果 JSON/PNG
5. `results/equivalence/SHA256SUMS.txt`
6. Git 标签 `vMAJOR.MINOR.PATCH`

任何会改变 RTL 或纯原生数字逻辑的修改，都必须重新运行：

```powershell
.\verification\run_full_regression.ps1
```
