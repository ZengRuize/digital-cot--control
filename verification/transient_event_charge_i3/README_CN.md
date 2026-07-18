# 四相数字 DCOT 切载事件、电荷与可达域验证 i3

本目录已完成 A0–I：A0–A2 基线/监测/快照重放，B–D 事件扫频、
因果时间线和电荷恒等式，E–F 预测器/消融，G 可达下界，H 确定性
触发器以及 I 安全动作原语。各阶段 execution 与 scientific 状态必须
分别读取，不能用已通过的执行门掩盖 H 的科学失败或事件初相结论的
不确定性。

## A0 冻结基线

- 生成模型基线：`b5b3fc1de290333fdf4ec69b58c2393a91b4f4a2`
- i2 证据提交：`250850a9b45374a399371c41f46d411525c039d5`
- i3 起始提交：`250850a9b45374a399371c41f46d411525c039d5`
- i3 证据提交：`PENDING_FINAL_COMMIT`
- 分支：`research/transient-event-charge-i3`
- 固定语义：`TON_COUNT_MAX=44 -> Q high 46 ticks`，
  `MIN_OFF_TICKS=20 -> minimum Q low 21 ticks`
- powergui 采样和最大步长均保持 `2 ns`

审计分别检查以下三棵受保护目录，并覆盖已提交差异、基线到工作树差异、
staged、unstaged 和 untracked 文件：

1. `model/` 与 `rtl/` 相对生成模型基线；
2. `results/theory_validation/` 相对生成模型基线；
3. `results/ccm_frf_diagnostics_i2/` 相对 i2 证据提交。

## 原工作区隔离

原工作区 `C:\Users\zengruize\Documents\design` 的
`model/four_phase_dcot.slx` 存在用户改动。i3 因而在独立
`C:\Users\zengruize\Documents\design_i3` worktree 中执行，绝不修改或还原原文件。

- 原文件工作树 blob：`1bf2e33b82bd74b7c6a777c0d195632de03a7672`
- 生成基线 blob：`9b4adecbeb0677ee185986c6d29e8f0399962565`

防中止自动化 `transient-event-charge-i3` 已创建；完成任务后应删除并保留其
创建/删除记录。`results/transient_event_charge_i3/logs/` 与运行时 `cache/`
不应进入最终 SHA256 清单，但失败和运行日志必须保留。

## 运行 A0 审计

必须使用包装器执行完整回归。包装器创建新的时间戳日志，不改写历史日志，
并把同次回归生成的 A/B JSON 的内部差异、相电流差、SHA-256、mtime 和回归
开始/结束时间绑定到同一日志。每次运行以“UTC 时间 + GUID”形成唯一 run-id，
run-id 必须是日志第一行并与文件名一致。包装器还绑定 Git HEAD/分支/状态快照、
自身及回归/审计脚本哈希，以及当前 worktree 11 个 RTL 文件的确定性 manifest。

包装器在子回归和共享 `results/equivalence/` 输出更新的整个期间持有排他锁；
并发运行会产生独立失败日志并以非零码退出。HDL 编译 DO 文件从自身目录动态
解析当前仓库 `rtl/`，日志必须证明实际编译根目录为当前 worktree，而不是原工作区。
完整回归会在 joint cosim 与闭环 RTL 两段各调用一次 HDL compile DO，因此原始
`HDLVERIFIER_COMPILED_RTL_ROOT` 必须恰好出现两次且两次相同；wrapper 另写唯一
`A0_COMPILED_RTL_ROOT` 和 `A0_HDL_COMPILE_ROOT_MARKER_COUNT=2` 汇总标志。

```powershell
pwsh -NoProfile -File .\verification\transient_event_charge_i3\run_a0_full_regression_i3.ps1
```

包装器成功后运行审计：

```powershell
& 'D:\MATLAB\bin\matlab.exe' -batch "addpath('verification/transient_event_charge_i3'); audit_protected_tree_i3();"
```

输出：`results/transient_event_charge_i3/protected_tree_audit.json`。

A0 仅当最新回归日志自身包含 `FULL_REGRESSION_PASS=1`、
`AB_INTERNAL_MISMATCH=0`、`AB_MAX_DI_A=0` 和全部规定零差异指标，绑定的
A/B JSON 哈希、时间与日志完全一致，且三棵保护树无任何差异时才通过。
日志选择不使用可被 `touch` 改变的 mtime，而按文件名中的 run-id 时间确定；
最新的失败或未完成日志不会被跳过，所有关键标志必须恰好出现一次。
只要目录中存在新版 UTC run-id 文件名，所有 legacy 本地时间日志都完全退出
候选集；仅在没有任何新版日志时才使用 legacy 日志，避免跨时区字符串混排。
MATLAB/ModelSim 底层控制台的已知乱码按原始 transcript 保留，不得据此删除或
改写失败日志；规范 A0 标志均为 ASCII，审计不依赖乱码文本。

审计入口先用原子替换写入 `pass=false` 的 `STARTED_PENDING` 证据，再开始读取、
解码和哈希；最终 PASS/FAIL 也通过临时文件原子替换，异常时保留失败证据，
不会遗留旧 PASS。

机器产物将 `execution_status` 与 `scientific_state` 分开：A0 的执行状态只能为
`PASS` 或 `IMPLEMENTATION_FAIL`；由于事件初相、电荷、预测器和可达域阶段尚未
运行，A0 的科研状态始终为 `NOT_RUN_DUE_TO_GATE`。兼容字段 `pass=true` 只代表
A0 审计执行通过，绝不代表科研结论通过。

## A1–A2 已关闭阶段门

- A1 临时 harness 的 logging 前后 Q、Vout、四相原始电流逐样点等价；
- A2 建立 4 个负载、`5 FSM states × 4 accumulator bins` 的 80 个
  `ModelOperatingPoint` 快照；
- 8 个固定代表快照与从 t=0 新鲜运行的重放在 Q、内部状态、事件序列、
  Vout 和四相原始电流上完全一致；
- 权威快照 bank key 为
  `6fc4c6b014086e57340f10ea93bb2053ca67401fe0ff563f5746f999be01a456`。

## B–D 事件和电荷验证

全量事件矩阵由 4 个规范切载、2 个固定 slew rate 和每个初始负载 20 个
快照构成，共 160 case。事件 sweep 只恢复 A2 operating point，并通过
`Simulink.SimulationInput`/`SimulationOutput` 注入临时根 Inport 负载轨迹；
发布 `model/`、`rtl/`、46/21 拍和 2 ns 基线均不改变。

```matlab
addpath('verification/transient_event_charge_i3');
b = run_event_phase_sweep_i3( ...
    'Smoke', false, 'ForceRerun', false, 'Resume', true);
d = validate_charge_identity_i3( ...
    'Smoke', false, 'ForceRerun', false, 'Resume', true);
```

权威 B/C run key 为
`79815eec051672de57b58e9073e1289e5c98f3d430cd7178a654ea782f5fefbd`：
160/160 case execution PASS，全部 post-load
`S0->S1->S2->S3->S4->threshold->set->accepted Q` 因果链 PASS。

D 首次全量运行保留了 154/160 的失败证据。首差异位于 operating-point
恢复后的第一个记录样点；该样点的四相原始电流约为下一 2 ns 物理解算样点的
一半，属于 Simscape/MOP 恢复输出边界，不属于连续物理轨迹。固定且对所有
case 相同的积分边界规则是：在插值和 `cumtrapz` 前丢弃恢复后的第一个记录
物理样点；不增加拟合项，也不修改 `0.2/0.1 mV` 门槛。修正后 160/160
数据质量和恒等式 PASS，最大全窗误差 `0.0006874576 mV`，首峰误差
`0.0001763643 mV`，相同内容哈希复验 `CACHE_HIT=1`。

当前科研状态仍分离记录：B/C execution 为 `PASS`，事件初相效应在 E/F
统计完成前为 `INCONCLUSIVE`；D 电荷恒等式为 `PASS`。

## E–F 预测器与消融

```matlab
addpath('verification/transient_event_charge_i3');
r = validate_transient_predictor_i3( ...
    'Smoke', false, 'ForceRerun', false, 'Resume', true);
```

D0 在同一初始负载和 slew 组内执行 leave-one-case-out，目标 case 不进入
平均响应延迟和总电流斜率标定。D1 显式加入 accumulator、FSM、频率码边界、
Q pattern/Q age 和 minimum-off/rejection 层级。D2 是规范允许的
event-conditioned physics replay：它使用精确 accepted/rejected 事件日程、
事件前 Vout/四相电流和冻结功率参数，但不读取目标 case 的未来 Vout 或未来
相电流，也不把事件日程写回 Simulink/Q/gate。

全量 160 case 中，D2 的峰值幅度和峰时判据均为 160/160 PASS，首个 causal
accepted Q 及 accepted/rejected 计数为零误差。D0 峰值 MAE 为
`3.5834478 mV`，D2 为 `0.7292389 mV`，改善 `79.6498%`，超过固定 30%
判据；相同 validation key 复验 `CACHE_HIT=1`。D0/D1 简化模型并未在全部
case 通过，且 full D2 的改善同时包含事件日程与功率物理，因此
`predictor_state=PASS`，但 `event_phase_effect_state` 仍保守记录为
`INCONCLUSIVE`，不把相关性写成独立因果证明。

## G 物理/架构可达下界

```matlab
addpath('verification/transient_event_charge_i3');
r = validate_reachable_bound_i3( ...
    'Smoke', false, 'ForceRerun', false, 'Resume', true);
```

Physics LB 在事件起点立即施加有利的四相最大斜率，单相投影不超过
`34.5 A`；Architecture LB 使用冻结的精确 DCOT Q 日程，并保留 46/21 拍、
OCP、10 ns 门驱、死区与体二极管路径。首次正式 smoke 前固定排序容差为
`0.35 mV`。全量 160/160 满足带该数值容差的
`physics_LB <= architecture_LB <= actual_peak`，最大原始
`architecture_LB-actual_peak` 为 `0.2977912 mV`，缓存复验
`CACHE_HIT=1`，因此 `reachable_bound_state=PASS`。

首轮 smoke 暴露了峰值落在积分窗口首样点时 MATLAB 标量 `trapz` 的实现边界；
该失败日志保留，统一把单样点零宽度区间定义为 `0 C`，未修改容差、模型或
下界物理定义，修正后 `checkcode=0`。

## H 确定性触发器

```matlab
addpath('verification/transient_event_charge_i3');
r = validate_trigger_latency_i3( ...
    'Smoke', false, 'ForceRerun', false, 'Resume', true);
```

阈值只由固定的 16 个 `S0_B1/S4_B4` calibration case 的命令前样本确定；
完整科学评估排除这些 case，使用其余 144 个 case，且不允许评估数据更新阈值。
比较 `ORACLE`、`VOLTAGE`、`CURRENT` 和 `COMBINED`。触发器只读取因果的
VFB/iave 数字码；未来物理负载/电流仅用于事后计算相对 ORACLE 的缺失电荷和
电容+ESR 延迟罚分，不参与触发决定，也不产生 Q/gate。

H execution 为 `PASS`，缓存复验 `CACHE_HIT=1`，但固定判据下科学状态为
`MODEL_FAIL`：144 个独立评估 case 中 COMBINED 无漏检，却有 26 个命令前
误触发 episode，P95/最大延迟为 `645.2083/695.8333 ns`，超过 smoke 前固定的
`250/500 ns`。该失败不通过调阈值或放宽门槛规避。I 的任务门控只要求
E/G 均 PASS，因此 H 失败证据保留，但不阻止按规范进入 I。

## I 安全动作原语

动作研究只使用 `verification/transient_event_charge_i3/generated/` 中的临时
harness。发布 `model/`、`rtl/` 没有新增动态 Ton、gamma 或 block 接口。
NQ 在新脉冲开始时锁存，gamma 只在 S3 后锁存，block 只屏蔽新 set；原 OCP、
46/21 拍、最短关断和 10 ns 门驱死区始终有效。

规范 action operating-point bank 为：

```text
bank key: 7a9012ffb2a22d11378e30b59f7929d4f688a36bf987a4140ec9b678028842df
snapshot count: 20
native ModelOperatingPoint: 20/20
```

两个早期 bank 因快照生成与消费端 logging 配置不一致而标记为
`NON_NORMATIVE_MOP_COMPATIBILITY_FAIL.json`，只保留为失败证据，不进入规范
结论。修正后 action-disabled 基线门控在 20 个代表快照上得到 Q、Vout 和四相
原始电流零差异。

full 动作扫描采用 4 个转换、每转换 5 个快照、每快照 6 个 coarse 动作，并对
合格 Pareto 邻域自动细化：

```text
baseline: 20/20 PASS
coarse: 120
refinement: 30
total actions: 150
simulated/pass: 105/105
REJECTED_BY_SAFETY: 45
posthoc safety failure: 0
interface bypass: 0
Pareto points: 35
```

90 个动作满足峰值改善和 IAE 非劣判据，最大峰值改善 `19.061945 mV`，最大
IAE 改善 `52.885576%`。50→100 A 的规范基线本身发生 OCP，其 30 个动作候选
全部由安全门控拒绝；这属于正确的失败保留，不通过绕过 OCP 制造收益。

动作只按 `ORACLE_LOAD_COMMAND_FOR_PRIMITIVE_CHARACTERIZATION` 表征。由于 H
仍为 `MODEL_FAIL`，这些结果不能宣称确定性在线部署可用。

## 总入口、报告和完整性

全量缓存复验和总报告聚合：

```matlab
addpath('verification/transient_event_charge_i3');
r = run_transient_event_charge_i3( ...
    'ForceRerun', false, 'Resume', true);
```

只读取已完成证据并重建报告：

```matlab
r = run_transient_event_charge_i3('AggregateOnly', true);
```

规范输出为：

```text
results/transient_event_charge_i3/TRANSIENT_EVENT_CHARGE_REPORT.md
results/transient_event_charge_i3/transient_event_charge_summary.json
results/transient_event_charge_i3/SHA256SUMS.txt
```

生成和验证 SHA256：

```powershell
pwsh -NoProfile -File .\verification\transient_event_charge_i3\generate_transient_i3_sha256.ps1
pwsh -NoProfile -File .\verification\transient_event_charge_i3\generate_transient_i3_sha256.ps1 -Verify
```

`logs/`、smoke/debug、运行时 progress/lock 和旧内容哈希目录不进入规范 SHA；
它们不得删除，并由非规范隔离清单记录路径、大小和 SHA256。
