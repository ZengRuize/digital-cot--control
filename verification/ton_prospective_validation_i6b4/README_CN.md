# i6B-4 预注册式前瞻验证

Phase A 只读取冻结的 i6A～i6B-3 证据，生成历史 family catalog、物理候选池、
6 个正式 prospective families、84 个状态、冻结模型参数与科学协议。Phase A 不启动
Simulink、HDL Verifier 或 Vivado/xsim。

```matlab
addpath('verification/ton_prospective_validation_i6b4');
freeze_prospective_protocol_i6b4();
```

协议文件必须先以独立 commit 提交并从 Git blob 重新读取。之后的 smoke 与正式矩阵
必须通过 `verify_protocol_immutability_i6b4` 门控。
