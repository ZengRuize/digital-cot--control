# i6B-4 预注册式独立负载转换族前瞻验证协议

- 冻结基线：`a270a52e1ee4a66dc879df5e596b0ab4250b7a2d`
- 科学载荷 SHA256：`5F408BB2691CA3E2884973729B0ABE2E57E48184743A4F7333BD5AAF3FA92CF4`
- 协议变更计数：`0`
- family 选择不使用模型预测、旧 TEST 性能或 OOD 性能。
- 本文件与 JSON 必须先提交，正式 prospective pair 才能运行。

## 正式 prospective families

| family | direction | initial A | final A | amplitude A | slew A/us |
|---|---:|---:|---:|---:|---:|
| PF01 | UP | 15 | 40 | 25 | 20 |
| PF02 | UP | 35 | 75 | 40 | 70 |
| PF03 | UP | 40 | 95 | 55 | 35 |
| PF04 | DOWN | 40 | 15 | 25 | 85 |
| PF05 | DOWN | 75 | 35 | 40 | 20 |
| PF06 | DOWN | 95 | 40 | 55 | 70 |

## Primary hypothesis

P0 M3C 与 P0 B5 按 transition-family mean regret 比较。独立统计单位为 6 个 family，不是 84 个 state 或 1680 个 pair。

## 预注册成功条件

1. false-safe = 0；
2. 至少 4/6 family 的 DeltaR_g < 0；
3. overall M3C mean regret < B5；
4. worst-family DeltaR <= 0.05；
5. group/alias/future/prospective-training leakage 均为 0；
6. protocol mutation count = 0。

## 正式统计

报告 family W/T/L、均值/中位数/最好/最坏/标准差、exact sign/binomial diagnostic、10,000 次 family bootstrap，以及 secondary state-cluster bootstrap。

## 冻结仿真语义

240 MHz、2 ns、NQ=46、Q-low=21 ticks、OCP=35 A、projected peak=34.5 A、Ton codebook 与历史 objective/safety 定义均保持不变。
