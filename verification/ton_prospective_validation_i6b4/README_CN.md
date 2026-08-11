# i6B-4 预注册式前瞻验证

Phase A 只读取冻结的 i6A～i6B-3 证据，生成历史 family catalog、物理候选池、
6 个正式 prospective families、84 个状态、冻结模型参数与科学协议。Phase A 不启动
Simulink、HDL Verifier 或 Vivado/xsim。

```matlab
addpath('verification/ton_prospective_validation_i6b4');
freeze_prospective_protocol_i6b4();
```

协议文件必须先以独立 commit 提交并从 Git blob 重新读取。之后的 smoke 与正式矩阵
必须通过 `verify_protocol_immutability_i6b4` 门控。

## Phase B 执行顺序

正式矩阵使用内容寻址 E 盘 case bank；中断后必须保持相同 run key，禁止删除已完成
case 或修改 `ton_prospective_i6b4_config.m` / `materialize_i6b4_matrix_runner.m`：

```powershell
pwsh -NoProfile -File .\verification\ton_prospective_validation_i6b4\run_resumable_prospective_matrix_i6b4.ps1
```

矩阵 `1680/1680 PASS` 后依次执行：

```powershell
pwsh -NoProfile -File .\verification\ton_prospective_validation_i6b4\run_resumable_observation_i6b4.ps1 -Smoke
pwsh -NoProfile -File .\verification\ton_prospective_validation_i6b4\run_resumable_observation_i6b4.ps1
```

```matlab
addpath('verification/ton_prospective_validation_i6b4');
evaluate_prospective_models_i6b4();  % 冻结参数只推理
```

冻结推理会生成真实波形 plan。波形重跑同样支持内容寻址恢复：

```powershell
pwsh -NoProfile -File .\verification\ton_prospective_validation_i6b4\run_resumable_waveforms_i6b4.ps1
```

```matlab
generate_i6b4_figures();
generate_i6b4_report();
```

所有 P0 waveform 图必须同图包含 `Fixed46 / B5 / M3C / Oracle`；P16 示例必须同图
包含 `Fixed46 / B5 / M8 / Oracle`。动作相同也不得删除基线标签。
若某 prospective state 没有任何 robust-safe Ton，policy 必须保持
`ABSTAIN_REQUIRED` 且 `selected_NQ` 为空。波形层仅允许把 Fixed46 作为
abstain 后底层基线的诊断轨迹，并必须在 manifest 与图例中明确标注，不能把
Fixed46 记作学习模型或 Oracle 的已选动作。

只有上述证据均完成后，才允许执行一次：

```powershell
pwsh -NoProfile -File .\verification\ton_prospective_validation_i6b4\run_final_regression_i6b4.ps1
```

最后运行 `validate_i6b4`、生成 SHA，暂存仅允许的两个 i6B-4 目录并执行索引/commit
blob 校验。`model/`、`rtl/`、i6A～i6B-3 历史证据和 46/21 拍语义始终冻结。
