# 四相数字 COT Verilog 转换说明

本目录由 `E:\Desktop\02_电源设计\8phase` 的数字控制逻辑转换而来，目标是保持算法和定宽时序语义，同时把 8 相调度改为 4 相。

## 模块映射

| 8 相参考 | 4 相文件 | 转换要点 |
|---|---|---|
| `average_current.v` | `dcot_average_current_4phase.v` | 8 路求和右移 3 位改为 4 路求和右移 2 位，保留一拍寄存 |
| `state.v` + 历史 `state.vvp` | `dcot_state_5cycle.v` | 根据可工作的编译工件恢复 `s0→s1→s2→s3→s4→s0` |
| `control.v` | `dcot_control_4phase.v` | 保留误差限幅、平均电流反馈、五拍流水和需求累加器；阈值改为 4 个 500,000 间隔 |
| `pulse_gen.v` | `dcot_pulse_gen.v` | 同步上升沿检测和可综合脉冲展宽 |
| `Ton_gen.v` | `dcot_ton_gen.v` | 注册式恒定导通计数和 reset 脉冲 |
| `pwm.v` | `dcot_pwm_latch.v` | 复位优先 SR-PWM、最小关断和逐相 OCP reset |

`dcot_4phase_top.v` 完成四相实例化，`dcot_4phase_cosim_wrapper.v` 冻结最终参数并导出 12 路联合仿真监视信号。

## 最终参数

```text
V_REF             = 4081
VTH1..4           = 2000000 / 1500000 / 1000000 / 500000
IAVE_SHIFT        = 0
IAVE_DIV_SHIFT    = 2
PULSE_TICKS       = 2
TON_COUNT_MAX     = 44
MIN_OFF_TICKS     = 20
IL_PK_LIMIT       = 7175 counts = 35 A/phase
```

时序语义需要按注册链解释：

- `TON_COUNT_MAX=44`：正常 Q 高约 46 拍，而不是 45 拍。
- `MIN_OFF_TICKS=20`：正常最短 Q 低约 21 拍。
- 240 MHz 下分别约为 191.667 ns 和 87.5 ns。

纯 Simulink 位真控制核严格复现上述语义，没有在模型侧单独补偿拍数。

## 监视端口

联合仿真 wrapper 输出顺序：

```text
Q1, Q2, Q3, Q4,
iave_mon, state_mon, accumulator_mon,
vtr_bus_mon, set_bus_mon, ton_reset_bus_mon,
ocp_bus_mon, pwm_reset_bus_mon
```

总线均以 phase 1 为 bit 0。

## ModelSim 回归

在项目根目录执行：

```powershell
.\sim\modelsim\run_equivalence.ps1
```

最终结果：12,000 拍、固定 seed `0x13579BDF`、0 error / 0 warning，四相 Q 上升沿为 29 / 29 / 30 / 30。状态文件和完整 RTL trace 位于：

- `results/rtl_equivalence_status.txt`
- `results/rtl_equivalence_trace.csv`

完整原生回放、真实 HDL Cosimulation 和闭环验证见项目根目录的 `verification/VERIFICATION_REPORT_CN.md`。
