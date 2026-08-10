# i6B-2 安全 Ton 状态—动作价值学习

训练入口严格使用 i6A/i6B-1 冻结的 group split、安全掩码和 objective：

```matlab
addpath('verification/ton_value_learning_i6b2');
build_ton_value_learning_dataset_i6b2;
train_ton_value_models_i6b2;
generate_ton_value_learning_report_i6b2;
```

主决策形式为：

```text
NQ* = argmin_{NQ in safe_set(x)} Jhat(x, NQ)
```

任何模型都不能绕过 `safe_mask`；OOD 无安全动作时保持 `ABSTAIN_REQUIRED`。
