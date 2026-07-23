# H 阶段 AI 数据集 smoke 失败证据

## 首次聚合失败

- A0 保护树门控通过。
- 在 all-token 覆盖计数处，MATLAB R2024b 的 `groupsummary` 不接受方法名
  `numel`，抛出：
  `Method 必须为有效的名称、函数句柄或包含有效方法的元胞数组。`
- 失败发生在任何 H 规范 CSV/MAT/schema/splits 发布之前。
- 修复仅将覆盖计数改为 `findgroups` + `splitapply(@numel, ...)`；
  不修改状态、token、成本定义、安全标签、split 或科学门槛。
