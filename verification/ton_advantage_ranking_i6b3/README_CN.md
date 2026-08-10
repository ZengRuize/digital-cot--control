# i6B-3：安全约束 Ton 优势/排序学习与分组鲁棒验证

本目录只执行冻结数据上的离线学习和科研统计，不修改或运行发布模型/RTL，也不重跑 i6A/i6B-1 的 1960-pair Vivado 矩阵。

入口：

```matlab
addpath('verification/ton_advantage_ranking_i6b3');
run_i6b3;
```

正式外层验证为按 `transition_group` 的 4 折 LOGO。超参数、标准化和 margin scale 仅使用每折 `TRAIN_INNER`；TEST/OOD 不用于选择。策略先应用冻结 `safe_mask`，空集合返回 `ABSTAIN_REQUIRED`。候选曲线和代表性实际波形均包含 fixed46 基线。
