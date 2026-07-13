# 四相 DCOT 理论验证套件

本目录是 `v1.0.1` 仓库上的研究分支验证层，模型与等价性证据基线为
`v1.0.0`。它只增加可复现实验 harness 和分析脚本，不改变发布 RTL、
最终闭环 `.slx`、控制参数或原切载轨迹。

## 冻结语义

- `TON_COUNT_MAX=44` 的实际 Q 高为 46 个 240 MHz 逻辑拍；
- `MIN_OFF_TICKS=20` 的实际最短 Q 低为 21 个逻辑拍；
- 累加器每 5 个逻辑拍更新一次，满阈值为 2,000,000；
- 四相事件顺序为 4→3→2→1；
- 原生逻辑必须继续与发布 RTL 逐拍一致。

## 入口与分类

| 分类 | 脚本 | 主要证据 |
|---|---|---|
| Q 时序 | `validate_q_timing.m` | 46/21 拍、OCP/复位截断、原生/RTL |
| 事件频率 | `validate_event_frequency.m` | `M=ceil(AT/u)`、`f=1/(M Tu)` |
| 相位槽位 | `validate_phase_slots.m` | 相序、`Mp`、`Sp` 与槽宽差 |
| 累积面积 | `validate_accumulated_area.m` | 首次越阈前后面积与清零时序 |
| 模式边界 | `validate_mode_boundary.m` | 13 个负载点的原始模拟电流判据 |
| DCM 电荷 | `validate_dcm_charge.m` | 逐 QH 脉冲积分与负载电流守恒 |
| CCM FRF | `validate_ccm_frf.m` | 40 个逐频单音输出阻抗工况 |
| 总入口 | `run_theory_validation_all.m` | 逻辑失败即停；物理失败保留并继续；报告与最终回归 |

## 运行

在仓库根目录执行：

```powershell
matlab -batch "addpath(fullfile(pwd,'verification','theory')); run_theory_validation_all();"
```

Q 时序 RTL 单元证明也可独立运行：

```powershell
.\verification\theory\run_q_timing_rtl.ps1
```

每个 `validate_*.m` 均可独立运行。逻辑精确关系失败会立即抛出错误；
失败前已生成的 CSV、JSON、MAT、PNG 和日志不会被删除。

模式、电荷和 FRF 属于物理理论适用性验证。它们的科学判据可以得到
FAIL（例如量化极限环使小信号 FRF 置信区间不收敛）；总入口仍会继续
运行其余物理项和最终发布回归，并在写完报告后以非零状态返回。不得把
这种 FAIL 通过重新调控制参数、放宽冻结语义或删除日志改写成 PASS。

总入口在最终报告和回归状态写完后自动执行
`generate_theory_sha256_manifest.ps1`，因此 `SHA256SUMS.txt` 是最后生成的
证据。单独重跑或人工修改任一结果后，也必须再次执行该脚本。

## 结果目录

所有研究结果集中写入 `results/theory_validation/`。权威汇总入口为：

- `THEORY_VALIDATION_REPORT.md`
- `theory_validation_summary.json`

发布基线结果仍位于 `results/equivalence/`，研究脚本不得用重调参数覆盖基线。
