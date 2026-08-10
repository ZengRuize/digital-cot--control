# i6B-1：Post-trigger 因果观测与延迟 Ton 验证

本阶段固定使用 i6A 的真实 Simulink + HDL Verifier + Vivado/xsim 动态 Ton 闭环模型。发布版 `model/`、`rtl/`、i6A 和 i6B-0 代码及结果保持冻结。

观测窗口固定为 `0/4/8/16` 个 240 MHz 逻辑拍。测试平台使用已知负载事件时刻对齐窗口，因此触发模式明确标记为：

```text
ORACLE_ALIGNED_DIAGNOSTIC
```

事件时刻不进入在线特征。本阶段只研究事件后的真实因果测量是否降低观测混叠，不宣称已经完成硬件在线事件检测器。

执行顺序严格为 A0 保护审计、A1 静态检查、A2 单状态观测 smoke、A3 三动作真实 Vivado smoke、A4 零窗口等价、B 正式196状态观测扫描、C 仅用 TRAIN 选择窗口、D 候选延迟矩阵、E 安全闭包/基线/数据集、F 报告和完整性。

大容量 case bank 位于：

```text
E:\DigitalCOTCache\i6b1\case_bank
```

该目录不提交 Git；正式聚合 CSV/MAT/JSON 和报告位于 `results/ton_post_trigger_i6b1/`。

## 可恢复矩阵与存储

正式矩阵使用内容寻址 run key，并在每个 pair 后原子写入 case MAT 与
`progress.json`。恢复命令为：

```powershell
pwsh -NoProfile -File `
  .\verification\ton_post_trigger_i6b1\run_resumable_post_trigger_matrix_i6b1.ps1 `
  -Phase Matrix -MaximumRestarts 20 -NoProgressLimit 3
```

驱动优先使用 E 盘临时目录；若可用空间低于 20 GB，则自动选择 F/D 盘。
`TEMP`、`TMP` 和 Simulation Data Inspector 存储使用同一专用目录，SDI
自动归档仅保留 1 个 run，并在 MATLAB 进程重启时清理专用非正式 SDI
数据。正式 case bank、失败日志与聚合证据不受该清理影响。实际选择记录在
`results/ton_post_trigger_i6b1/runtime_storage_relocation.json`。

## 正式聚合与最终验证

矩阵到达 1960/1960 后执行：

```matlab
addpath('verification/ton_post_trigger_i6b1');
run_post_trigger_i6b1( ...
    RunStatic=true, ...
    RebuildObservationAggregate=false, ...
    AggregateMatrix=true, ...
    GenerateReport=true);
```

最终回归在冻结 i6B-0 提交的独立 detached worktree 中运行，避免回归脚本
生成的诊断文件污染当前仅允许的两个目录：

```powershell
pwsh -NoProfile -File `
  .\verification\ton_post_trigger_i6b1\run_final_regression_i6b1.ps1
```

随后重新生成报告、生成 SHA256 并依次验证工作树、索引和提交对象：

```powershell
pwsh -NoProfile -File `
  .\verification\ton_post_trigger_i6b1\generate_i6b1_sha256.ps1
pwsh -NoProfile -File `
  .\verification\ton_post_trigger_i6b1\verify_i6b1_commit_artifacts.ps1 `
  -Commit ':'
pwsh -NoProfile -File `
  .\verification\ton_post_trigger_i6b1\verify_i6b1_commit_artifacts.ps1 `
  -Commit HEAD
```

OOD 若没有安全动作，oracle 指标必须保持
`NOT_APPLICABLE_NO_SAFE_ORACLE`，策略输出必须保持 `ABSTAIN_REQUIRED`；
不得回退到不安全的 NQ46 来制造可评价样本。
