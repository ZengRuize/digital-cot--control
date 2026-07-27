# i5 最终化首次执行错误证据

- 时间：2026-07-27 18:58 HKT
- 阶段：`finalize_transient_safety_dataset_i5`
- 类型：实现错误，不是科学门槛失败
- 首处位置：`finalize_transient_safety_dataset_i5>writeMarkdown` 第 317 行
- MATLAB 错误：中间点索引生成了包含 48 个值的逗号分隔列表。
- 根因：`git_status_at_generation` 的 cell array 未在 `struct(...)` 构造时封装，导致 summary 被扩展为 48 元 struct array。
- 修复：将字段值改为 `{gitStatus}`，保证 summary 为标量 struct。
- 科学结果影响：无；A0–I 与完整回归结果均未被修改。

