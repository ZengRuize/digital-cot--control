# 四相数字 DCOT i6B-1 Post-trigger 因果验证报告

生成时间（UTC）：2026-08-10T01:24:18.264Z

## 结论

- 执行状态：PASS
- 科学状态：DATASET_READY_FOR_VALUE_LEARNING
- 正式验收：PASS
- 发布就绪：true
- 首个执行失败：NONE
- 首个科学失败：NONE
- 首个已恢复执行事件：D0_CAUSAL_FEATURE_REFERENCE_DEFINITION_MISMATCH
- 46/21 拍、240 MHz、2 ns、OCP 35 A、投影峰值 34.5 A 均保持冻结。
- 触发模式为 `ORACLE_ALIGNED_DIAGNOSTIC`；本阶段未证明可部署事件检测器。

## Git 与工具链

- 分支：`research/ton-post-trigger-causal-i6b1`
- 起始 HEAD：`e6be5b9e102c27ca272b47d4a886c1c4da7032da`
- 报告生成 HEAD：`e6be5b9e102c27ca272b47d4a886c1c4da7032da`
- 跟踪分支：``
- 生成时远端 HEAD：``
- MATLAB：24.2.0.2740171 (R2024b) Update 1
- Vivado：UNAVAILABLE
- 模型 SHA256：`0273D1FC9A4E8BFB8D560C6A6BBC873D5F2819BC026FCEB3667A153C55636DFF`
- Wizard manifest SHA256：`F63A308AC01F6A4CE5FABA92F0DE76E84324244ED7861206817D107866187111`

## 基线观测扫描

- 196 个状态、196 条 baseline 轨迹、784 行窗口特征；i6A 原始轨迹复用 0，新仿真 196。
- d=0 使用冻结事件精确样点；正窗口使用 previous/ZOH，避免未来 2 ns 泄漏。
- 早期 190 mismatch 来自把 linear 与 previous 两种事件电流定义混为同一参考；保留失败证据后，冻结 NQ46 case 参考为 0 mismatch。

## 零窗口与窗口选择

- d=0：1960 pairs，mismatch=0。
- 选择仅使用 TRAIN：`16` ticks；TEST used=false，OOD used=false。
- 选择规则：Relative to d=0, conflict count and conflicting-alias regret must not increase and at least one must strictly decrease; choose smallest positive window and minimum-regret window.

## 初始可辨识性审计（零延迟 oracle 仅用于选窗）

| ticks | split | classes | conflicts | conflict states | weighted regret | oracle status |
|---:|---|---:|---:|---:|---:|---|
| 0 | OOD | 14 | N/A | N/A | N/A | NOT_APPLICABLE_NO_SAFE_ORACLE |
| 0 | TEST_HELD_OUT | 14 | 14 | 42 | 0.0211516397035 | PASS |
| 0 | TRAIN | 56 | 14 | 42 | 0.00886338345579 | PASS |
| 4 | OOD | 14 | N/A | N/A | N/A | NOT_APPLICABLE_NO_SAFE_ORACLE |
| 4 | TEST_HELD_OUT | 14 | 14 | 42 | 0.0211516397035 | PASS |
| 4 | TRAIN | 56 | 14 | 42 | 0.00886338345579 | PASS |
| 8 | OOD | 15 | N/A | N/A | N/A | NOT_APPLICABLE_NO_SAFE_ORACLE |
| 8 | TEST_HELD_OUT | 14 | 14 | 42 | 0.0211516397035 | PASS |
| 8 | TRAIN | 56 | 14 | 42 | 0.00886338345579 | PASS |
| 16 | OOD | 16 | N/A | N/A | N/A | NOT_APPLICABLE_NO_SAFE_ORACLE |
| 16 | TEST_HELD_OUT | 19 | 11 | 31 | 0.0211379220053 | PASS |
| 16 | TRAIN | 60 | 11 | 32 | 0.00728158636004 | PASS |

## 真实延迟矩阵与安全闭包

| ticks | pairs | sim s | false-safe | abstain states | oracle mean | B1 mean regret | delay penalty | latch ticks min/med/max |
|---:|---:|---:|---:|---:|---:|---:|---:|---|
| 16 | 1960 | 84244.068 | 0 | 70 | 1.50210732869 | 0.116852413271 | 0.00453523804986 | 0/2/48 |

- 矩阵 run key：`d554fc8c2b39ee86dd4f537c7f745de80b277dd97a84c1e45305f1361e6e5ffd`；完成 1960/1960；minimum-off、dead-time、shoot-through、接口旁路、X/Z 违规均为 0。
- 安全闭包：PASS；false-safe TRAIN/TEST/OOD=0/0/0。

## 延迟 oracle、策略与 Pareto

| ticks | split | policy | n | mean objective | mean regret | p95 regret | gain vs fixed46 | fallback | projection | abstain |
|---:|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 16 | OOD | B0_FIXED_46 | 0 | N/A | N/A | N/A | N/A | 42 | 0 | 42 |
| 16 | OOD | B1_DIRECTION_FIXED_TON | 0 | N/A | N/A | N/A | N/A | 42 | 0 | 42 |
| 16 | OOD | B2_DIRECTION_LOAD_LUT | 0 | N/A | N/A | N/A | N/A | 42 | 0 | 42 |
| 16 | OOD | B3_PHYSICS_TON_SELECTOR | 0 | N/A | N/A | N/A | N/A | 42 | 0 | 42 |
| 16 | OOD | B4_ROBUST_MINMAX_TON | 0 | N/A | N/A | N/A | N/A | 42 | 0 | 42 |
| 16 | OOD | B5_NEAREST_NEIGHBOR_TON | 0 | N/A | N/A | N/A | N/A | 42 | 0 | 42 |
| 16 | TEST_HELD_OUT | B0_FIXED_46 | 42 | 1.41783300844 | 0.228515429964 | 0.41359529653 | 0 | 0 | 0 | 0 |
| 16 | TEST_HELD_OUT | B1_DIRECTION_FIXED_TON | 42 | 1.21513490832 | 0.0258173298384 | 0.0566920624049 | 0.142963310149 | 0 | 0 | 0 |
| 16 | TEST_HELD_OUT | B2_DIRECTION_LOAD_LUT | 42 | 1.21513490832 | 0.0258173298384 | 0.0566920624049 | 0.142963310149 | 0 | 0 | 0 |
| 16 | TEST_HELD_OUT | B3_PHYSICS_TON_SELECTOR | 42 | 1.38428116989 | 0.194963591416 | 0.321824366712 | 0.023664168028 | 0 | 0 | 0 |
| 16 | TEST_HELD_OUT | B4_ROBUST_MINMAX_TON | 42 | 1.29691477869 | 0.10759720021 | 0.27205755161 | 0.0852838303476 | 0 | 0 | 0 |
| 16 | TEST_HELD_OUT | B5_NEAREST_NEIGHBOR_TON | 42 | 1.21513490832 | 0.0258173298384 | 0.0566920624049 | 0.142963310149 | 0 | 0 | 0 |
| 16 | TRAIN | B0_FIXED_46 | 84 | 1.81401071903 | 0.311903390342 | 0.913195354978 | 0 | 28 | 0 | 28 |
| 16 | TRAIN | B1_DIRECTION_FIXED_TON | 84 | 1.61895974196 | 0.116852413271 | 0.64265470976 | 0.107524710314 | 28 | 0 | 28 |
| 16 | TRAIN | B2_DIRECTION_LOAD_LUT | 84 | 1.61895974196 | 0.116852413271 | 0.64265470976 | 0.107524710314 | 28 | 0 | 28 |
| 16 | TRAIN | B3_PHYSICS_TON_SELECTOR | 84 | 8.07323634076 | 6.57112901207 | 37.2672888652 | -3.45048987642 | 28 | 14 | 28 |
| 16 | TRAIN | B4_ROBUST_MINMAX_TON | 84 | 1.63199217248 | 0.129884843793 | 0.64265470976 | 0.10034039195 | 28 | 0 | 28 |
| 16 | TRAIN | B5_NEAREST_NEIGHBOR_TON | 84 | 1.5072475559 | 0.00514022720752 | 0.0304552429316 | 0.169107690443 | 28 | 0 | 28 |

- Pareto 窗口：`0,16` ticks。
- OOD 无安全 oracle 时保持 `NOT_APPLICABLE_NO_SAFE_ORACLE`/`ABSTAIN_REQUIRED`，不强制 Ton 标签。

## 数据集门控

- readiness：READY_FOR_VALUE_LEARNING
- false-safe=0，group leakage=0，alias leakage=0，future/posthoc online feature=0。
- 训练形式为 `(causal_post_trigger_features, candidate_NQ) -> objective_score/safe_mask`；本阶段不训练正式 AI。

## 最终延迟可辨识性指标

| ticks | split | classes | conflicts | conflict states | weighted regret | oracle mean | status |
|---:|---|---:|---:|---:|---:|---:|---|
| 0 | OOD | 14 | N/A | N/A | N/A | N/A | NOT_APPLICABLE_NO_SAFE_ORACLE |
| 0 | TEST_HELD_OUT | 14 | 14 | 42 | 0.0211516397035 | 1.17700062867 | PASS |
| 0 | TRAIN | 56 | 14 | 42 | 0.00886338345579 | 1.49757209064 | PASS |
| 16 | OOD | 16 | N/A | N/A | N/A | N/A | NOT_APPLICABLE_NO_SAFE_ORACLE |
| 16 | TEST_HELD_OUT | 19 | 9 | 25 | 0.0204437850499 | 1.18931757848 | PASS |
| 16 | TRAIN | 60 | 11 | 32 | 0.0134930964197 | 1.50210732869 | PASS |

## 回归与未解决问题

- FULL_REGRESSION_PASS=1。
- 完整回归工作树 model/rtl 差异数=0。
- 尚未解决：真实可部署 causal trigger detector 不在本阶段范围内。
