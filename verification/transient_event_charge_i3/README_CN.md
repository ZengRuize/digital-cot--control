# 四相数字 DCOT 切载事件、电荷与可达域验证 i3

本目录当前完成 A0 基线与追溯审计脚手架。后续阶段尚未运行，不能把
A0 执行通过解释为事件初相、电荷恒等式、预测器或可达域的科学通过。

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
