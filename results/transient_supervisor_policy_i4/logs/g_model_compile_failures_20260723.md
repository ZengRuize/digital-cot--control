# G 阶段模型编译失败证据

本文件保留 `four_phase_dcot_supervisor_harness_i4.slx` 首次冷启动编译期间依次暴露的问题。下列失败均发生在 G 规范仿真之前，不得从历史证据中删除。

## 首次失败序列

1. 新生成目录缺少 `init_four_phase_dcot.m`，导致模型初始化回调无法解析。
2. `Oracle_Trigger_Step` 的 `double` 输出直接进入布尔逻辑，编译期数据类型不一致。
3. 布尔锁存复位支路错误使用 `uint16` 零常量，Switch 两个数据输入类型不一致。
4. `sfix14` 相电流最大值直接与安全阈值比较；为保持阈值单位和定点语义明确，比较前增加显式 `double` 转换。
5. 电压导数分数为 `int16`，阈值常量为 `double`，关系运算器输入类型不一致；阈值改为精确 `int16(2)`。

## 修复后的编译证据

- 冷启动通过 `Simulink.SimulationInput` 调用 `sim`，成功返回 `Simulink.SimulationOutput`。
- 初始化输出仍明确为：
  - `TON_COUNT_MAX=44`
  - `registered Q-high=46 ticks`
  - `effective min-off=21 ticks`
- 随后访问 `out.logsout` 的失败仅表示尚未给所需信号设置 streaming 标记，不代表模型编译或仿真失败。
- 旧 i3 `ModelOperatingPoint` 不能直接装入修改后的 supervisor 模型；Simulink 按模型 checksum 正确拒绝。G 阶段必须生成 supervisor 专属快照银行，不得绕过该门控。

## 当前模型身份

- `four_phase_dcot_supervisor_harness_i4.slx`
  - 首次编译通过且尚未持久化 supervisor 日志标记时 SHA256:
    `2826abcbfdd6ade0ce9baa738143859167830b7a9eaec65b69f99f4563aea097`
  - 按 `model_read -> model_edit -> model_read/model_check` 工作流，仅将 8 条既有
    supervisor 观测线的 `DataLogging` 设为 `on` 后 SHA256:
    `3a127f196c407bc39d03d902564e7804b68ab4fde3dcdea91f54cde74ad570a1`
  - 快照恢复审计发现 disabled 模式也会消耗首次检测锁存后，仅在新
    `Deployable_Trigger` 内加入 `Deployable_Candidate_Gate`，使候选只在
    mode=3 时进入锁存；经子系统 `model_read` 和 `model_check` 验证后的 SHA256:
    `2f3f825c1196f611322f13b8ea7643ae96a3cfa5ec4e064f3a7e51072899b560`
  - 首次 G smoke 生成 4 个专属快照后，在第一条 disabled 重放处被
    ModelOperatingPoint checksum 门控拒绝。原因是 mode/oracle 当时仍由
    Constant 参数驱动，运行时改值被视作模型变化。失败日志：
    `g_online_supervisor_smoke_20260723.log`，SHA256
    `0815246224b52540d21f4a69f9bb7fc405042f8410d829f7781d4c8e18632ba2`。
  - 保留失败签名和旧快照银行后，将 mode、方向、token、oracle pulse
    改为生成 harness 的 4 个额外根级 Inport，并逐层传入原生 supervisor；
    `delta_i_A` 仍为根端口 1。更新后模型 SHA256:
    `d2a7a98f3237902399f4ed1cdf131103b5c5b8dfaf4693afc0ee68919ba3f227`
  - 第二次 smoke 已采用 5 个根级 Dataset 输入，但快照生成时
    `SignalLogging=off`、重放时为 `on`，仍被 ModelOperatingPoint 配置
    checksum 正确拒绝；该失败保留于
    `g_online_supervisor_smoke_retry_20260723.log`。随后将快照与重放的
    SignalLogging、FinalStateName 和 SaveCompleteFinalSimState 配置对齐。
  - 第三次 smoke 已越过 ModelOperatingPoint checksum 门控并运行第一条
    disabled 重放，但 `extractTrace` 在首个 `i3_vout` 查询处停止。该失败
    保留于 `g_online_supervisor_smoke_retry2_20260724.log`，对应 run key
    `f5bf205c6f6df0aad4b3c848e7aabc775aae4d1182506eb2d4afe54fa290a69e`。
  - 按权威 `prepare_action_harness_i3.m` 映射，通过逐层
    `model_read -> model_edit -> model_read/model_check` 将 G 所需的
    52 条 i3 trace 信号和 8 条 i4 supervisor 信号持久化；60 条必需
    Dataset 名称均恰好出现一次。额外 i3 动作诊断信号继续保留，但不进入
    G 规范聚合。更新后模型 SHA256:
    `249e490b012015924cbf5453e5ad844d9909a43fd47fdf968cb1f03594744c8d`。
  - 第四次 smoke 已越过 `i3_vout` 查询并构造 Dataset，但
    `extract_causal_timeline_i3` 在首条 case 的 schema 门控发现 i4
    `extractTrace` 未将已记录的 `i3_vfb_logic/i3_il*_logic` 装入
    `trace.logic`。失败保留于
    `g_online_supervisor_smoke_retry3_20260724.log`，run key
    `130c4cbce31810065d7295efcde931005d68756dd036754c9174a629021ef0bc`。
    随后仅补齐提取映射，不改模型、控制语义或科学门槛。
  - `powergui/EquivalentModel1/State-Space` 是 Specialized Power Systems
    仿真时动态生成的内部等效模型，不是保存于 harness 的用户控制逻辑；
    禁止 Function 类模块的审计必须区分该运行期基础设施与保存的 i4 逻辑。
  - 第五次 smoke（`g_online_supervisor_smoke_retry4_20260724.log`，run key
    `ea338bfd0296dca17671cbda46467fca2a8fa1d29f5fe566bbb1a5e7fe0936b5`）
    已完成 4 个快照和 16 条 case，Q mismatch 与时间基差异为零，但 disabled
    精确等价因 `max dVout=2.886579864025407e-15 V`、
    `max dIphase=1.7053025658242404e-13 A` 而按原判据停止。首条失败
    `T020_080_R010_L020_S0_B1__BASELINE_DISABLED` 的首个外部负载命令
    差异出现在事件后 18 ns，幅值为 `7.105427357601002e-15 A`。
    根因是 G 以左结合的
    `(snapshot_absolute_time_s + event_start_s) + ramp_duration_s`
    计算 ramp 结束绝对时间，而冻结 i3 规范请求以
    `snapshot_absolute_time_s + (event_start_s + ramp_duration_s)`
    计算；两者相差 1 ULP。后续仅统一请求时间的运算顺序，不改模型、
    快照状态、2 ns 时间基、46/21 拍语义或精确零差异门槛。
  - 第六次 smoke（`g_online_supervisor_smoke_retry6_20260724_004325.log`，
    run key
    `72dd5201dcfa09177d9c824c02c83a3c8074ea3febe83a956d72461803c93e3a`）
    验证上述修复使 `T020_080_R010_L020_S0_B1` disabled case 的 Q、
    Vout、四相电流和时间基全部精确相等。其余三个 smoke case 仍保留
    末位差异；逐字段检查发现 `state_action_base_states.csv` 的十进制
    往返使快照、事件和停止绝对时间相对冻结 i3 MAT 请求偏移数个 ULP。
    后续 G 运行将 CSV 仅作为可移植索引，并从每条冻结 i3
    `event_case.mat` 恢复权威二进制时间戳；不覆盖 i3 证据或 E 阶段 CSV。
  - 第七次 smoke（`g_online_supervisor_smoke_retry7_20260724_004746.log`，
    run key
    `464ca6e716438e1d60fa9034fb40e99371cccc1b131fdcbe78412992abe67216`）
    完成 4 个快照、16 条 case，`I4_G_EXECUTION_STATUS=PASS`、
    `I4_G_DISABLED_EQUIVALENCE=1`。全部 disabled case 的 Q、Vout、四相
    电流和时间基均达到原始精确零差异判据；科学状态继续由冻结 C 触发器
    结果判为 `MODEL_FAIL`，未放宽任何科学门槛。
- `init_four_phase_dcot.m`
  - SHA256: `e7ff640c3561e15cc3d53120464a2979963a716abdea31d3b5f293a6eb5ba1c8`
