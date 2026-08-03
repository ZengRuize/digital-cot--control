# Ton 拍数单输入 Vivado/xsim 联合仿真 i6A

本目录只包含研究版动态 Ton RTL、Vivado/xsim 验证、Wizard 生成的
HDL Cosimulation block、闭环研究模型与数据集构建脚本。发布版
`model/`、`rtl/` 以及 i1–i5 证据保持冻结。

唯一外部动作是 `ton_nq_cmd[7:0]`，其数值就是下一次合法脉冲的实际
Q 高拍数。`ton_override_enable=0` 时严格恢复基线实际 Q 高 46 拍；
命令使能时裁剪到 `[28,54]`。每相只在自身 Q 低期间锁存命令，Q 高
期间的命令变化不影响当前脉冲。

模型来源：

- `E:\Desktop\cot\four_phase_dcot_adc_full_pi_ton_ctrl_vivado_simulink.slx`
- `E:\Desktop\cot\four_phase_dcot_adc_full_pi_ton_ctrl_vivado_cosim.slx`

两份 PI 源模型、Vivado wrapper 与 ADC 标定的控制参考均为
`V_REF=3932 counts`（1.000 V）。i6A 的在线 `Vout_error_counts`
特征也绑定 3932；旧非 PI 模型使用过的 4081 不进入本任务。

工具链：

- MATLAB/Simulink/HDL Verifier R2024b Update 1
- AMD Vivado Simulator/xsim 2023.1
- 逻辑时钟 240 MHz
- powergui 和最大 solver step 均为 2 ns

参考实现：

- `E:\Desktop\COT60-100\v1_20260728` 仅用于复用外部 Ton ZOH、
  Inport `Interpolate=off`、物理高侧门极和原始相电流采集方式。
- 参考工程固定在提交
  `e3ce34726ca5a03aef310f8313a7aca522889c1d`、标签
  `v1.0.0-cot60-100`；复核时工作树为空。
- 该参照工程的旧接口数值是 `TON_COUNT_MAX`，实际 Q 高拍数为
  `TON_COUNT_MAX + 2`；i6A 的 `ton_nq_cmd` 直接表示实际 Q 高拍数。
  因此参照工程的 `Ton=52` 对应 i6A `NQ=54`，而 `Ton=60` 对应
  `NQ=62`、超出 i6A 冻结范围 `[28,54]`，不得直接照搬。
- 未复用旧模型中的 `TimingScaleFactor=0.99999984`；所有 i6A
  Vivado Cosim block 的时间缩放均为 1。

模型与初始化参数核对：

| 参数 | COT60-100 | i6A 实际模型 | 处理 |
|---|---:|---:|---|
| `V_REF` | 3932 counts | 3932 counts | 保持 |
| `L` | 200 nH/相 | 200 nH/相 | 保持 |
| `DCR` | 10 mΩ/相 | 10 mΩ/相 | 保持 |
| `Cout` | 7.26 mF | 7.26 mF | 保持 |
| `ESR` | 90 µΩ | 90 µΩ | 保持 |
| `Ron_HS/Ron_LS` | 1/1 mΩ | 1/1 mΩ | 保持 |
| PI | `Kp=128, Ki=20/256` | `Kp=128, Ki=20/256` | 保持 |
| 逻辑时钟 | 240 MHz | 240 MHz | 保持 |
| powergui/最大步长 | 2 ns/2 ns | 2 ns/2 ns | 保持 |
| Ton 输入插值 | ZOH，Inport off | ZOH，Inport off | 保持 |
| Ton 数值语义 | `TON_COUNT_MAX` | 实际 Q 高拍数 `NQ` | 按 `NQ=Ton+2` 映射 |

主要运行顺序：

```powershell
pwsh -NoProfile -File `
  .\verification\ton_code_only_vivado_cosim_i6a\run_full_regression_i6a.ps1 `
  -Stage initial
```

```matlab
validate_ton_static_models_i6a();
validate_ton_transient_matrix_i6a(Smoke=true);
validate_ton_safety_closure_i6a(Smoke=true);
validate_ton_policy_baselines_i6a(Smoke=true);
build_ton_ai_dataset_i6a(Smoke=true);

validate_ton_transient_matrix_i6a();
validate_ton_safety_closure_i6a();
validate_ton_policy_baselines_i6a();
build_ton_ai_dataset_i6a();
```

```powershell
pwsh -NoProfile -File `
  .\verification\ton_code_only_vivado_cosim_i6a\run_full_regression_i6a.ps1 `
  -Stage final
```

状态矩阵包含冻结 i5 的 168 个 CCM 状态，并增加 14 个 DCM 和
14 个 BCM 状态；正式目标为 196 状态、10 个 Ton 码、1960 个真实
Vivado/xsim closed-loop pair。`case_bank/` 是内容寻址的可恢复非规范
缓存，不进入规范 SHA256 清单。

当前正式时间计划要求每个最早事件前至少经过 300 us 稳态建立。
不得把旧的亚 100 us case 迁移到该计划。推荐先把缓存迁移到 E 盘，
再启动无 `LegacyRunKey` 的可恢复矩阵：

```powershell
pwsh -NoProfile -File `
  .\verification\ton_code_only_vivado_cosim_i6a\relocate_i6a_cache_to_e.ps1 `
  -ProjectRoot (Resolve-Path '.').Path

$env:TEMP = 'E:\Temp\zengruize'
$env:TMP = 'E:\Temp\zengruize'
pwsh -NoProfile -File `
  .\verification\ton_code_only_vivado_cosim_i6a\run_resumable_transient_matrix_i6a.ps1 `
  -MaximumAttempts 24 `
  -MaximumNoProgressAttempts 3 `
  -ProjectRoot (Resolve-Path '.').Path
```

恢复器只有在矩阵、科学验收和最终完整回归均通过时才输出 PASS。
矩阵完成后按以下顺序形成两阶段证据提交：

1. 复核安全闭包、六策略、数据集、最终回归和保护树后，选择性暂存
   i6A 源码、根级结果、300 us pilot、最终回归日志和保留的首次失败
   证据；禁止使用会纳入 case bank 或临时目录的宽泛暂存命令。
2. 创建 scientific evidence commit。
3. 在该提交上运行 `generate_ton_i6a_report()`，使报告记录准确的
   scientific evidence commit。
4. 生成并校验工作树 SHA256：

```powershell
pwsh -NoProfile -File `
  .\verification\ton_code_only_vivado_cosim_i6a\generate_ton_i6a_sha256.ps1 `
  -ProjectRoot (Resolve-Path '.').Path
pwsh -NoProfile -File `
  .\verification\ton_code_only_vivado_cosim_i6a\generate_ton_i6a_sha256.ps1 `
  -ProjectRoot (Resolve-Path '.').Path -Verify
```

5. 选择性暂存报告、更新后的总汇总和三份清单，创建 final evidence
   commit；随后直接从最终提交对象复验每个原始 Git blob：

```powershell
pwsh -NoProfile -File `
  .\verification\ton_code_only_vivado_cosim_i6a\verify_ton_i6a_commit_artifacts.ps1 `
  -ProjectRoot (Resolve-Path '.').Path -Commit HEAD
```
