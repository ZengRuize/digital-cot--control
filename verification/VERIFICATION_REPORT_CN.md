# 四相 DCOT Verilog / Simulink 联合仿真验证报告

## 1. 结论

四相数字恒定导通时间（Digital Constant-On-Time，DCOT）控制器已完成 RTL、纯 Simulink 原生位真模型和四相 Buck 闭环功率级的联合验证。最终结果为 **PASS**：

- ModelSim 定向/随机测试：12,000 拍，0 error、0 warning。
- RTL CSV 回放到纯原生控制核：12 路输出总不一致数 0，未知值数 0。
- 同一 `.slx` 内真实 HDL Cosimulation：12 路输出总不一致数 0，未知值数 0。
- 相同 Buck 功率级闭环 A/B：四相 Q 脉冲不一致数 0，内部监视量不一致数 0，Vout、电流和全部切载指标差值均为 0。
- 纯原生控制器未使用 MATLAB Function、Fcn、Interpreted MATLAB Function、MATLAB System 或 S-Function。

权威结果文件：

- [逻辑回放摘要](../results/equivalence/equivalence_summary.json)
- [真实 HDL 联仿摘要](../results/equivalence/joint_cosim_summary.json)
- [闭环 A/B 摘要](../results/equivalence/closed_loop_ab_metrics.json)
- [最终模型静态审计](../results/equivalence/model_audit_summary.json)
- [闭环 A/B 波形](../results/equivalence/closed_loop_ab.png)
- [SHA-256 清单](../results/equivalence/SHA256SUMS.txt)

## 2. 最终交付模型

| 文件 | 用途 | 结论 |
|---|---|---|
| `model/four_phase_dcot_logic_native.slx` | 纯 Simulink 原生位真控制核 | 12 路逐拍等价 |
| `model/four_phase_dcot_logic_equiv.slx` | 原生控制核与 HDL Cosimulation 同模型对比 | 12 路逐拍等价 |
| `model/four_phase_dcot_native_bittrue.slx` | 原生位真控制核 + 四相 Buck 功率级 | 闭环切载 PASS |
| `model/four_phase_dcot_rtl_cosim.slx` | 实时 ModelSim RTL + 同一四相 Buck 功率级 | 闭环切载 PASS |
| `model/four_phase_dcot.slx` | 原 v0033 功率级改造基准，保留用于追溯 | 不是最终 A/B 入口 |

最终纯原生模型和 RTL 联仿模型都由同一 `four_phase_dcot.slx` 复制后仅替换控制器。静态审计确认两者的模型工作区、MOSFET、L/DCR、Cout/ESR、powergui 和求解器关键参数不一致数均为 0。

## 3. 参考设计与四相化

### 3.1 参考来源

- 数字控制逻辑：`E:\Desktop\02_电源设计\8phase`
- 功率级与离散采样：`E:\Desktop\4cot\versions\v0033_20260612_114553_trigger_synchronized_ramp`

最终模型不依赖上述目录运行；所需 RTL、功率级、参数、构建脚本和验证脚本均已保存在本项目内。

### 3.2 控制器分类

该控制器是闭环、需求累加型 DCOT，不是固定频率 PWM，也不是传统模拟迟滞比较器 COT。核心数据流为：

```text
Vout ADC + 四相电流 ADC
        ↓
五状态算术流水：误差限幅、平均电流、iramp
        ↓
23 位需求累加器 + 四个等间隔阈值
        ↓
四相 set 脉冲、恒定导通计数、最小关断、逐相 OCP
        ↓
四相门极驱动与 Buck 功率级
```

8 相平均电流改为 4 相求和后算术右移 2 位；8 个阈值改为 4 个 500,000 间隔阈值，同时保持 0…2,000,000 的完整累加周期。参考目录中受损的两状态 `state.v` 没有沿用，而是根据历史编译工件恢复 `s0→s1→s2→s3→s4→s0` 五状态序列。

## 4. 冻结参数与时序

### 4.1 RTL 参数

| 参数 | 值 |
|---|---:|
| `V_REF` | 4081 counts |
| `VTH1..4` | 2,000,000 / 1,500,000 / 1,000,000 / 500,000 |
| `IAVE_SHIFT` | 0 |
| `IAVE_DIV_SHIFT` | 2 |
| `PULSE_TICKS` | 2 |
| `TON_COUNT_MAX` | 44 |
| `MIN_OFF_TICKS` | 20 |
| `IL_PK_LIMIT` | 7175 counts，即 35 A/相 |
| 启动复位 | 从 `t=0` 起 8 个 `Ts_logic` |

需要区分参数名和 Q 波形语义：注册式 `ton_reset` 再经过 PWM 锁存器后，`TON_COUNT_MAX=44` 对应正常 Q 高约 46 拍，即 191.667 ns；`MIN_OFF_TICKS=20` 对应最短 Q 低约 21 拍，即 87.5 ns。原生模型严格复现这一 RTL 行为，因此两侧等价；旧文档中的“45 拍 / 20 拍”不能作为实际 Q 脉宽。

### 4.2 功率级与采样

| 项目 | `.slx` 参数引用 | 解析值 | 处理 |
|---|---|---:|---|
| 输入 / 输出参考 | `Vin` / `Vo_ref` | 12 V / 1 V | 保留 |
| HS / LS `Ron` | `Ron_HS` / `Ron_LS` | 1 mΩ / 1 mΩ | 保留 |
| 体二极管 | `Rd_body` / `Vfd_body` | 0.1 Ω / 0 V | 保留参考模型理想化设置 |
| 每相电感 | `L` | 200 nH | 保留 |
| 每相 DCR | `DCR_L1` | 10 mΩ | 保留 |
| 输出电容 | `Cout` | 7.26 mF | 保留 |
| 电容 ESR | `ESR_C` | 90 µΩ | 保留 |
| 电压/电流 ADC | `Ts_ctrl` | 40 ns | 保留 |
| 电流 ADC 延迟 | `5*Ts_ctrl` | 200 ns | 保留 |
| 电流 ADC 比例 | `IL_adc_counts_per_A` | 205 counts/A | 保留 |
| 数字逻辑周期 | `Ts_logic` | 4.166666666666667 ns | 240 MHz |
| powergui | `powergui_Ts` | 2 ns，Discrete/TBE | 保留 |
| 最大求解步长 | `max_step_cont` | 2 ns | 保留 |
| 门极死区 | v0033 GateDriver | 10 ns | 保留 |

求解器为 `Variable-step / VariableStepAuto`，`RelTol=1e-3`，最大步长由 `max_step_cont=2 ns` 冻结。powergui 使用离散 TBE，采样时间为 2 ns。

### 4.3 HDL 时间映射

240 MHz 周期不能用整数 ps 精确表示。最终联仿使用：

- Simulink：`Ts_logic = 1/240e6 s`。
- ModelSim 分辨率：1 fs。
- 强制 HDL 时钟周期：`4,166,666 fs`。
- `TimingScaleFactor = 0.99999984`。
- 12 个 HDL 输出端口均保存完整精度 `4.1666666666666668e-9 s`。

这样 Simulink 的精确逻辑周期映射为整数 HDL tick，避免 R2024b Wizard 把周期文本截短为 `4.1667e-9` 后造成采样不整除。

## 5. 逻辑级验证

### 5.1 ModelSim 定向/随机测试

命令：

```powershell
.\sim\modelsim\run_equivalence.ps1
```

结果：

| 指标 | 结果 |
|---|---:|
| 周期数 | 12,000 |
| 固定 seed | `0x13579BDF` |
| 随机激励 | 11,488 拍 |
| 负电流覆盖 | 10,783 拍 |
| Q1…Q4 上升沿 | 29 / 29 / 30 / 30 |
| 编译 | 0 error / 0 warning |
| 运行 | PASS |

输入在下降沿更新，输出在下一上升沿后 1 ps 采样，覆盖 reset、误差钳位边界、正负满量程电流、OCP 和固定种子随机输入。

### 5.2 CSV 回放到纯原生控制核

比较 12 路：`Q1..Q4`、`state`、`iave`、`accumulator`、`vtr`、`set`、`ton_reset`、`ocp` 和 `pwm_reset`。

| 指标 | 结果 |
|---|---:|
| 周期数 | 12,000 |
| 总不一致数 | 0 |
| 未知值数 | 0 |
| 非整数监视值 | 0 |
| 禁止 Function 类块 | 0 |
| 结论 | PASS |

### 5.3 同一模型内真实 HDL Cosimulation

`four_phase_dcot_logic_equiv.slx` 同时运行原生控制核和 ModelSim RTL；联合仿真前会自动重新编译当前 RTL，避免误用旧 `work` 库。

| 指标 | 结果 |
|---|---:|
| 周期数 | 12,000 |
| 比较信号 | 12 路 |
| 总不一致数 | 0 |
| X/Z 数量 | 0 |
| 结论 | PASS |

## 6. 四相 Buck 闭环 A/B

### 6.1 工况与验收门槛

仿真时长为 2.05 ms，负载为 `10→60→100→50→20 A`，切换斜率为 10 A/µs。自动门槛包括：

- 五个平台均值误差 ≤ 20 mV；切载全过程最坏参考误差 ≤ 50 mV。
- 平台纹波 ≤ 10 mV p-p；每次切载下陷和过冲 ≤ 50 mV。
- 四相均有 50…1000 kHz 的开关活动。
- 平台相电流最大不平衡 ≤ 0.5 A。
- 保留 ADC/延迟链后的相电流峰值 ≤ 36 A。
- 四相高低侧无直通；所有记录信号无 NaN/Inf。
- 原生与 RTL 的 Q、内部监视量、Vout 和四相电流满足严格 A/B 阈值。

### 6.2 稳态平台

原生与 RTL 结果完全相同：

| 负载 | Vout 均值 | 纹波 p-p | 每相频率约值 | 相电流不平衡 |
|---:|---:|---:|---:|---:|
| 10 A | 1.015773 V | 0.951 mV | 263.34 kHz | 0.020 A |
| 60 A | 0.991553 V | 3.042 mV | 538.66 kHz | 0.044 A |
| 100 A | 0.985974 V | 2.719 mV | 592.55 kHz | 0.048 A |
| 50 A | 0.992864 V | 4.188 mV | 525.56 kHz | 0.194 A |
| 20 A | 0.996952 V | 1.033 mV | 485.15 kHz | 0.051 A |

### 6.3 切载瞬态

| 事件 | 最大下陷 | 最大过冲 |
|---|---:|---:|
| 10→60 A | 39.186 mV | 0.146 mV |
| 60→100 A | 19.477 mV | 1.651 mV |
| 100→50 A | 1.932 mV | 23.804 mV |
| 50→20 A | 0.179 mV | 14.807 mV |

其他结果：

- 切载验证区间 Vout：0.972103…1.016209 V。
- 最坏参考误差：27.897 mV。
- 保留 ADC/200 ns 延迟链后的四相最大值：34.688 / 34.385 / 34.317 / 34.478 A。
- 四相最小 ADC 电流均为 -1.205 A，主要受保留的 200 ns 电流采样延迟影响。
- 四相高低侧直通：未检测到。

### 6.4 原生与 RTL 差值

| A/B 指标 | 结果 |
|---|---:|
| Q1…Q4 总不一致数 | 0 |
| `state/iave/accumulator/set` 总不一致数 | 0 |
| Vout 最大绝对差 | 0 mV |
| Vout RMSE | 0 mV |
| 四相电流最大绝对差 | 0 A |
| 平台均值、纹波、切载过冲/下陷差 | 全部 0 |
| 结论 | PASS |

## 7. 原生模块合规与模型审计

纯原生数字逻辑完全由标准 Simulink 块搭建，包括 Unit Delay、Switch、Sum、Gain、Compare、Saturation、Data Type Conversion、逻辑运算和原生子系统。未使用：

- MATLAB Function
- Fcn
- Interpreted MATLAB Function
- MATLAB System
- S-Function

RTL 联仿模型只白名单 1 个 `modelsimlib/HDL Cosimulation` 桥；其余适配逻辑仍为原生块。四个最终控制器/对比模型的结构检查均为 `healthy`，无未连接端口或悬空信号错误。

## 8. 工具环境

| 工具 | 版本 |
|---|---|
| MATLAB | 24.2.0.2740171，R2024b Update 1 |
| Simulink | 24.2，R2024b |
| HDL Verifier | 24.2，R2024b |
| Simscape Electrical | 24.2，R2024b |
| ModelSim SE-64 | 10.6d |
| 操作系统 | Windows 11，Build 26200 |

R2024b 会提示 ModelSim 10.6 为非当前认证版本，但本机实测 FLI 库加载、共享内存握手、1 fs 精度、完整编译和 2.05 ms 联合仿真均成功。ModelSim 日志为 0 error / 0 warning，因此本任务未切换到 Vivado 备选方案。

## 9. 复现方法

### 9.1 一键完整回归

在仓库根目录的 PowerShell 中执行：

```powershell
.\verification\run_full_regression.ps1
```

脚本依次运行 ModelSim 12,000 拍测试、CSV 原生回放、同模型真实 HDL 联仿、2.05 ms 闭环 A/B、静态模型审计和 SHA-256 清单生成。成功结束时输出：

```text
FULL_REGRESSION_PASS=1
```

### 9.2 单独打开模型

```matlab
projectRoot = pwd; % 从仓库根目录启动 MATLAB
cd(fullfile(projectRoot, 'model'));
open_system('four_phase_dcot_native_bittrue.slx');
% 或：open_system('four_phase_dcot_rtl_cosim.slx');
```

RTL 联仿前须在 MATLAB 进程中具备 ModelSim 许可证；记录环境使用：

```matlab
setenv('MGLS_LICENSE_FILE','D:\modelsim\LICENSE.TXT');
```

已提交的 HDL Verifier 生成文件包含记录工作区的绝对路径，联仿启动脚本也记录本机 ModelSim 安装和许可证路径。克隆到其他目录或机器后，须先更新 `verification/generate_modelsim_cosim.m` 与 `verification/launch_modelsim_cosim_batch.m` 中的路径并重新生成 HDL Verifier 工件；随后先运行逻辑级联仿，再执行完整回归。`v1.0.1` 仅新增 Web/GPT 文档入口，本报告对应的模型与验证证据基线为 `v1.0.0`。

## 10. 建模边界

- 功率级继承 v0033 的理想化体二极管参数，适用于控制、切载和等价性验证，不用于精确损耗或热设计。
- 35 A 结果基于保留的 40 ns ADC 与 200 ns 延迟链，不能替代无限带宽模拟峰值测量。
- 负载变化下每相开关频率改变，是需求累加型 DCOT 的预期行为，不是固定频率 PWM 异常。
- ModelSim 10.6d 虽实测可用，但 MathWorks R2024b 不再将其列为当前认证版本；迁移机器时应先运行逻辑级联合仿真确认兼容性。
