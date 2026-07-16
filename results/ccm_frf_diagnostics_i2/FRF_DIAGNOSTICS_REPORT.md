# 四相 DCOT CCM FRF 诊断报告 i2

- 分支：`research/ccm-frf-diagnostics-i2`
- HEAD：`b5b3fc1de290333fdf4ec69b58c2393a91b4f4a2`
- 固定基线：`b5b3fc1de290333fdf4ec69b58c2393a91b4f4a2`
- 执行状态：**PASS**
- 科学结论：**MODEL_FAIL_AT_PRIMARY_ELIGIBLE_POINTS**
- 因果证据结论：**MISMATCH_REMAINS_WITH_CODE_QUANTIZATION_CONFOUNDING**
- 最终完整回归：**PASS**

## 冻结约束审计

`TON_COUNT_MAX=44` 保持实际 Q 高 **46 拍**；`MIN_OFF_TICKS=20` 保持实际最短 Q 低 **21 拍**。本轮没有修改 VREF、增益、阈值、OCP、功率级参数或2 ns 离散化，也没有加入失配、噪声、温度或 AI。

- `model/`、`rtl/` 相对 b5b3fc1 零差异：**PASS**

- 当前分支为 `research/ccm-frf-diagnostics-i2`：**PASS**
- 历史 `ccm_frf*` 证据相对基线零差异：**PASS**
- 历史 M0 连续模型源相对基线零差异：**PASS**

## 长时批处理与检查点恢复

记录 `4` 个持久批处理 job、`13` 份元数据；失败记录 `7`（其中启动环境失败 `1`），失败证据全部保留：**PASS**。编排失败不参与科学 `MODEL_FAIL` 判定。

运行中源码兼容性审计 `1` 份：数值 payload 全部兼容 **PASS**，需要按当前签名重建聚合 `1` 份，科学 payload 被改变 `0` 份。

B 阶段逐工况来源：`LEGACY_ATTESTED` `3` 个，内嵌当前 generation provenance `9` 个。legacy 产物仅通过固定 SHA256 allowlist 接纳；其余工况由内容寻址检查点恢复或本轮生成。

## A. FRF 三态判定

历史 40 点重分类：PASS `0`、MODEL_FAIL `0`、INCONCLUSIVE `40`。数据质量不通过的点没有被宣布为模型失效。

历史 acceptance prefix limit = `0 kHz`；physical model limit = `NOT_ESTABLISHED`，两者未混用。

## B. 低频收敛诊断

负载 50/60/80/100 A、频率 0.5/1/2 kHz，固定丢弃 5 周期，检查 32/64/128 周期嵌套窗口。128 周期数据质量合格 `6/12`，科学状态 `INCONCLUSIVE`。命令负载和实测物理负载均独立计算 FRF。

## C. 扰动幅值与频率码诊断

完成 `60` 个点；质量合格 `25`。区域：LINEAR `0`、CROSS_CODE `2`、STRONG_NONLINEAR `10`、INCONCLUSIVE `48`。

比例性判定至少需要两个质量合格幅值；单个参考点的 R² 为 N/A，并保持 `INCONCLUSIVE`，不得把 N/A 当作 PASS。

逐 S4 更新 `u[k]`/`M_inst[k]` 共 `107520000` 条，其中`M_inst[k]=ceil(AT/u[k])`；完整 `M_event[j]` 区间 `1243292` 条，定义为相邻完整 accumulator clear 之间的 S4 更新拍数。瞬时码切换次数与事件间隔分布分列，未把两种 M 混用。

频率码逐工况 MAT 数量：`60/60`，逐文件 schema/signature/u-M 定义/S4 对齐/元数据深度审计：`60/60`，manifest 与文件集合一致且深度门通过：**PASS**。SHA256 清单在报告写入前已校验，并由总入口在报告写入后重新生成和逐项校验；`cache/` 与所有 `*.log` 不入清单。

## D. 静态局部斜率

完成 `20` 个差分斜率和 `44` 个稳态工作点；M0 静态 Zout=`0.134285453 mΩ`。每个 ±扰动分别使用命令/物理负载分母，并记录 M 及码边界距离。质量合格 pair `4/20`，可用的独立增量 Km 基点 `1/4`；不合格静态证据保持 INCONCLUSIVE。

## E. M0/M1 模型比较

统计严格分为两组，未把同一 1 A 工况的 32/128 周期结果重复加权：

- 幅值扫描 32 周期：`60` 点；M0 PASS/MODEL_FAIL/INCONCLUSIVE = `0/2/58`；M1 = `0/0/60`。
- 主验收 128 周期：`12` 点；M0 PASS/MODEL_FAIL/INCONCLUSIVE = `0/1/11`；M1 = `0/0/12`。

M0 保持固定 Km 方程，但每个点的事件保持使用该动态 FRF 工况自身实测事件频率。M1 使用独立静态 ±扫描得到的增量 `Km1_incremental`；静态割线 Km 仅作辅助证据，未作回退，也未用 FRF 数据拟合。Km 的 95% 区间以预先固定的 513 点均匀网格传播，所报包络是 sampled-grid extrema，不宣称连续区间解析全局极值。

因果解释顺序为：数据质量/收敛 → 线性区与 THD → 瞬时频率码切换及 M 分布 → 静态差分与 0.5 kHz FRF 一致性 → M0/M1 幅相判据。M0/M1 同时失败本身不能证明连续模型结构错误；仅在高质量、LINEAR、单码、静态/FRF 在各自 CI 下相互一致，并且静态差分和 FRF 对 M0/M1 的幅值差异下置信界都超过 1 dB 的严格点，才报告“支持结构性失配”，不报告“证明”。

60 个不重复工况中的因果证据计数：占用率增量 Km 改善支持 `0`；具有小幅单码 PASS 对照的码量化限制支持 `0`（其中 M0/M1 同趋势 `0`）；仅码混杂、无合格 PASS 对照 `2`；满足三方 CI 严格门的结构性失配支持 `0`。

## 两类频率上限（严格分列）

- acceptance prefix limit：仅使用 1 A、128 周期主验收点；每个频率四负载都必须 PASS，并从最低频率形成连续前缀。
- physical model limit：使用 60 个不重复物理工况（1 A采用 128 周期结果）；同一频率、同一幅值四负载必须全部 eligible 且 PASS，同时该频率的其他 eligible 点也必须全部 PASS，不允许 eligible MODEL_FAIL 或 eligible INCONCLUSIVE。它是最高直接测试合格频率，不等同于 acceptance prefix。

| 模型 | acceptance prefix limit/kHz | physical model limit |
|---|---:|---|
| M0 | 0 | NOT_ESTABLISHED |
| M1 | 0 | NOT_ESTABLISHED |

## 第一处科学失败

```json
{
  "category": "primary_scientific_model_failure",
  "source": "convergence_128_cycles",
  "load_A": 50,
  "frequency_Hz": 500,
  "amplitude_peak_A": 1,
  "measurement_quality_pass": 1,
  "measurement_quality_reason": "accepted",
  "M0_state": "MODEL_FAIL",
  "M0_reason": "magnitude",
  "M1_state": "INCONCLUSIVE",
  "M1_reason": "confidence_interval_overlaps_acceptance_boundary"
}
```

## 第一处不可判定

```json
{
  "category": "inconclusive_primary_comparison",
  "source": "convergence_128_cycles",
  "load_A": 50,
  "frequency_Hz": 500,
  "amplitude_peak_A": 1,
  "measurement_quality_pass": 1,
  "measurement_quality_reason": "accepted",
  "M0_state": "MODEL_FAIL",
  "M0_reason": "magnitude",
  "M1_state": "INCONCLUSIVE",
  "M1_reason": "confidence_interval_overlaps_acceptance_boundary"
}
```

排序固定为当前 128 周期主验收、收敛前缀、32 周期幅值扫描、静态工作点/差分对、历史三态；每组内按频率、负载、幅值或周期数升序。科学失败不与不可判定混为同一字段。

## 尚未解决问题

- M0 remains MODEL_FAIL at 2 canonical eligible conditions.
- 60 canonical conditions remain M1 INCONCLUSIVE.
- 6/12 convergence points remain INCONCLUSIVE at 128 cycles.
- 48 amplitude-sweep conditions remain INCONCLUSIVE.
- 18 static operating points remain INCONCLUSIVE.
- 16 static differential pairs remain INCONCLUSIVE.
- 40 immutable historical FRF points remain INCONCLUSIVE.
- M1 physical model limit is not established under the strict same-amplitude/all-load rule.
- M0 physical model limit is not established under the strict same-amplitude/all-load rule.

## 最终完整回归

- `FULL_REGRESSION_PASS=1`
- `NATIVE_RTL_TOTAL_MISMATCH=0`
- `NATIVE_RTL_UNKNOWN_COUNT=0`
- `NATIVE_RTL_FORBIDDEN_BLOCKS=0`
- `NATIVE_RTL_EQUIVALENCE_PASS=1`
- `JOINT_COSIM_TOTAL_MISMATCH=0`
- `JOINT_COSIM_UNKNOWN_COUNT=0`
- `JOINT_COSIM_EQUIVALENCE_PASS=1`
- `NATIVE_CLOSED_LOOP_PASS=1`
- `RTL_CLOSED_LOOP_PASS=1`
- `AB_Q_MISMATCH=0`
- `AB_INTERNAL_MISMATCH=0`
- `AB_MAX_DV_MV=0`
- `AB_MAX_DI_A=0`
- `CLOSED_LOOP_AB_PASS=1`
- `AB_JSON_PASS=1`
- `FINAL_MODEL_AUDIT_FORBIDDEN_NATIVE=0`
- `FINAL_MODEL_AUDIT_FORBIDDEN_RTL=0`
- `FINAL_MODEL_AUDIT_PARAMETER_MISMATCH=0`
- `FINAL_MODEL_AUDIT_PASS=1`

- SHA256 最终清单在本报告和 summary 写入后由 runner 重新生成并以 `-Verify` 逐项校验。

## 运行命令

1. `matlab -batch "addpath('verification/ccm_frf_diagnostics_i2'); validate_frf_three_state_i2();"`
2. `matlab -batch "addpath('verification/ccm_frf_diagnostics_i2'); validate_frf_convergence_i2();"`
3. `matlab -batch "addpath('verification/ccm_frf_diagnostics_i2'); validate_frf_amplitude_sweep_i2();"`
4. `matlab -batch "addpath('verification/ccm_frf_diagnostics_i2'); validate_local_static_slope_i2();"`
5. `matlab -batch "addpath('verification/ccm_frf_diagnostics_i2'); validate_frf_model_comparison_i2();"`
6. `matlab -batch "addpath('verification/ccm_frf_diagnostics_i2'); run_ccm_frf_diagnostics_i2('RunDiagnostics',false);"`
7. `pwsh -NoProfile -File .\verification\run_full_regression.ps1`
8. `pwsh -NoProfile -File .\verification\ccm_frf_diagnostics_i2\generate_frf_diag_sha256.ps1`
9. `pwsh -NoProfile -File .\verification\ccm_frf_diagnostics_i2\generate_frf_diag_sha256.ps1 -Verify`

## 主要交付物

- `FRF_DIAGNOSTICS_REPORT.md`
- `diagnostics_summary.json`
- `frf_convergence.csv`
- `frf_convergence.json`
- `frf_convergence.png`
- `frf_amplitude_sweep.csv`
- `frf_amplitude_sweep.json`
- `frf_amplitude_sweep.png`
- `frequency_code_occupancy.csv`
- `frequency_code_occupancy.json`
- `frequency_code_occupancy.png`
- `local_static_slope.csv`
- `local_static_slope.json`
- `local_static_slope.png`
- `model_comparison.csv`
- `model_comparison.json`
- `model_comparison.png`
- `SHA256SUMS.txt`
- `frequency_code_trace.mat`
- `frequency_code_trace_manifest.csv`
- `frequency_code_cycle_stats.csv`
- `event_interval_histogram.csv`
- `frequency_code_traces/*.mat`（逐工况完整 S4 记录）
