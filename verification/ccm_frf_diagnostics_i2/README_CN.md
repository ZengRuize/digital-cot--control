# CCM FRF 诊断套件 i2

本目录在 `b5b3fc1` 的四相 DCOT 理论验证基线上新增诊断层，目标是区分：

- 测量窗口/置信区间尚未收敛；
- 数字累加器频率码量化或跨码行为；
- M0 固定 `Km` 近似；
- 数据质量与线性度均合格后仍存在的连续模型结构误差。

## 冻结约束

- `TON_COUNT_MAX=44` 的实际 Q 高保持 46 拍；
- `MIN_OFF_TICKS=20` 的实际最短 Q 低保持 21 拍；
- 发布 `model/`、`rtl/` 不修改；
- VREF、增益、累加阈值、OCP、功率级参数和 2 ns 离散化不修改；
- 历史 `results/theory_validation/ccm_frf*` 只读，不覆盖；
- 1 dB/10° 判据及 0.5 dB/5° 数据质量 CI 门限不放宽。

所有模型插桩均通过 MATLAB/Simulink API 施加到 `tempdir` 中的发布模型副本。临时 OCP
锁存器和日志探针没有反馈控制器或功率级，临时模型不会作为发布模型保存。

## 三态优先级

1. 数据质量、CCM、OCP、时标域或线性度不合格：`INCONCLUSIVE`；
2. 具备模型判定资格且误差满足原 1 dB/10° 判据：`PASS`；
3. 具备模型判定资格但误差超限：`MODEL_FAIL`。

数据质量不通过时不得输出 `MODEL_FAIL`。

扰动幅值的比例性至少需要同组两个质量合格点；单个参考点的 R² 为 N/A，
必须保持 `INCONCLUSIVE`，不能把 N/A 当作通过。只有在该门、码迹质量和动态
事件频率质量均通过后，才允许标记 `LINEAR` 或 `CROSS_CODE`。

## 运行

```powershell
matlab -batch "addpath('verification/ccm_frf_diagnostics_i2'); run_ccm_frf_diagnostics_i2();"
```

若长时诊断阶段已经完成，可跳过全部诊断仿真，只执行完整回归、冻结审计、
报告和 SHA256 最终化：

```powershell
matlab -batch "addpath('verification/ccm_frf_diagnostics_i2'); run_ccm_frf_diagnostics_i2('RunDiagnostics',false);"
```

`RunDiagnostics` 默认值为 `true`，因此原总入口行为不变。诊断阶段需要与完整
回归分开执行时，可先使用 `'RunFullRegression',false`；之后必须使用上面的
`'RunDiagnostics',false` 最终化入口，不能把阶段 PASS 当作最终交付 PASS。

各阶段也可独立执行：

```powershell
matlab -batch "addpath('verification/ccm_frf_diagnostics_i2'); validate_frf_three_state_i2();"
matlab -batch "addpath('verification/ccm_frf_diagnostics_i2'); validate_frf_convergence_i2();"
matlab -batch "addpath('verification/ccm_frf_diagnostics_i2'); validate_frf_amplitude_sweep_i2();"
matlab -batch "addpath('verification/ccm_frf_diagnostics_i2'); validate_local_static_slope_i2();"
matlab -batch "addpath('verification/ccm_frf_diagnostics_i2'); validate_frf_model_comparison_i2();"
```

仿真按工况写入 `results/ccm_frf_diagnostics_i2/cache/`。B/C/D 三个长时阶段均先
建立工况契约，再把 worker 端分析结果原子发布为“工况 ID + 内容哈希”的不可变
MAT 检查点；重新启动时逐工况复核 schema、契约、源码签名、内嵌 provenance 与
SHA256，只补算缺失或结构不兼容的点。所有工况齐备后才生成同频率、同幅值或同
基准负载的聚合缓存，因此进程中断不会迫使已经完成的合格工况重跑。

`cache/postsim_artifacts/` 只保存 worker 发布过程及历史失败证据；正式恢复不依赖
随机 `tp*.mat` 文件名，而是从工况目标基址解析唯一的内容哈希产物并再次核验
SHA256。来自早期长跑、尚未内嵌新 provenance schema 的 50/60/80 A、500 Hz
收敛产物，仅能通过仓库中固定的 SHA256 allowlist 接纳，并明确标记为
`LEGACY_ATTESTED`、`generation_provenance_embedded=false`；其他孤儿产物不得手工
拼接或冒充正式缓存。缓存目录不进入版本库。需要强制重跑时传入
`'ForceRerun', true`。

持久批处理的提交元数据、启动环境失败分类和恢复后的 job ID 另存为
`results/ccm_frf_diagnostics_i2/*batch_job*.json`。Windows 会话、临时路径或
headless 图形环境异常与科学质量门分开记录：只有通过工况契约与数据质量门的结果
才进入模型判定，编排失败不会被归类为 `MODEL_FAIL`，原失败日志也不会删除。

## 最终化与 SHA256 时序

总入口在写报告前生成并校验一次清单，在 `FRF_DIAGNOSTICS_REPORT.md` 和
`diagnostics_summary.json` 写入后再次生成并使用 `-Verify` 逐文件校验。这样最终
清单覆盖最终版报告和 summary，同时避免 summary/清单的自引用时序错误。

```powershell
pwsh -NoProfile -File .\verification\ccm_frf_diagnostics_i2\generate_frf_diag_sha256.ps1
pwsh -NoProfile -File .\verification\ccm_frf_diagnostics_i2\generate_frf_diag_sha256.ps1 -Verify
```

`SHA256SUMS.txt` 自身、`cache/` 以及所有 `*.log` 均不进入清单。日志仍作为失败
证据保留，但活动日志在 runner 返回后还可能继续写入，因此禁止把它们纳入运行中
生成的清单。任何受清单覆盖的结果或验证脚本发生变化后，都必须重新生成并校验。
不要把单独调用 `ccm_frf_diag_generate_report` 当作最终化：报告和 summary 的写入会
使写入前清单过期；手工调用后必须再次执行上面的 Generate 和 `-Verify`。

最终报告门会逐个加载 60 个 `frequency_code_traces/*.mat`，核验 trace manifest
一一对应、当前源码签名、schema 4、`u/M` 存储类型与长度、
`M_inst=ceil(AT/u)`、S4 对齐、工况元数据和文件字节数；任一项失败均不能通过
`RunDiagnostics=false` 最终化。同时检查 `frequency_code_trace.mat`、逐周期码统计
和事件间隔直方图。

## 频率码定义

- `M_observed`：相邻完整累加器清零事件之间的 S4 更新拍数；这是实际事件码；
- `M_predicted_from_u_start`：`ceil(AT/u_start)`；仅为瞬时预测码；
- 每个工况的逐 S4 更新 `u[k]`/`M_inst[k]` 完整记录保存在
  `frequency_code_traces/<case>.mat`；汇总文件 `frequency_code_trace.mat`
  保存完整累加器事件区间及索引清单；
- 占用率明确区分事件概率与按实际 M 加权的时间占用率。

S4 记录的时间戳按“寄存状态 S4 → S0 的更新边沿”定义。日志探针可能以固定状态
相位记录该边沿，校正量为 `logged_state_phase*Ts_logic`，重建边沿时间为
`logged_time - logged_state_phase*Ts_logic`；这里的
`logged_state_phase` 是实测注册相位，不使用 `p+1` 推断。`S4_alignment_pass` 由
“日志只落在单一状态相位、相邻更新严格为 5 个逻辑拍、校正后时间与重建网格误差
满足门限”三项实际证据共同判定，不是常量或自报字段。

M1 仅由独立静态 `+/-Delta I` 扫描得到的占空占用率增量与 `u` 增量计算
工作点相关的增量 `Km`；静态割线只作为辅助证据，不回退为 M1，也不使用同一
FRF 数据回拟合。M1 的 `Km` 95% 区间使用预先固定的 513 点均匀采样网格传播到
动态幅值、圆周相位和静态幅值；报告称其为 sampled-grid extrema，不把离散网格
包装成连续区间全局极值的数学证明。

32 周期行是首个测量前缀，其置信区间可独立使用，但没有更短前窗可供漂移比较；
64/128 周期行才同时包含相邻前缀收敛证据。静态增量 `Km` 的置信区间按差分量
无协方差传播，作为保守近似，因此报告中的结构性失配结论只表述为“支持”，
不表述为“证明”。

最终 summary 分别保存 `first_scientific_failure` 与 `first_inconclusive`，不会把
不可判定伪装成模型失败。当前主验收、收敛前缀、幅值扫描、静态工作点/差分对和
不可变历史三态均纳入固定排序的首差异搜索。
