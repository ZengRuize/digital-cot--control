# i4 动作 token 可追溯派生

本库只读使用 i3 已提交 Pareto 证据；未修改 model/、rtl/ 或 i1–i3 规范证据。

- i3 Pareto SHA256：`37cf9f19f47cfdbe37ac2c81856a040d432d679c2c3eac15a0f7920ccaa50c01`
- epsilon：峰值 0.250 mV，IAE 相对 1.0%
- 离散参数簇：8；token：10
- 冻结语义：Q 高 46 拍，Q 低最短 21 拍。

## 方法

先按 direction/action_type/nq/gamma/block/hold 做离散聚类，再用固定 epsilon 检查簇代表的支配关系；所有 exact action token 必须逐一回链到 i3 Pareto case。
安全投影沿用 i3：同相再次接受、相位槽无重叠、34.5 A 预测峰值裕量、基线无 OCP。失败 pair 标为 REJECTED_BY_SAFETY 且不仿真。

## Token

| token | role | direction | action | nq | gamma | block | hold | source cases |
|---|---|---|---|---:|---:|---:|---:|---:|
| T00_BASELINE | BASELINE | BOTH | BASELINE | 46 | 1 | 0 | 0 | 0 |
| T01_UP_CONSERVATIVE | UP_CONSERVATIVE | UP | UP_GAMMA_NQ | 46 | 1.25 | 0 | 1 | 1 |
| T02_UP_BALANCED | UP_BALANCED_IAE | UP | UP_GAMMA_NQ | 46 | 1.5 | 0 | 2 | 2 |
| T03_UP_PEAK_PRIORITY | UP_PEAK_IAE_PRIORITY | UP | UP_GAMMA_NQ | 46 | 2 | 0 | 2 | 4 |
| T04_UP_EXTENDED_NQ | UP_EXTENDED_NQ | UP | UP_GAMMA_NQ | 52 | 1.25 | 0 | 1 | 1 |
| T05_DOWN_CONSERVATIVE | DOWN_CONSERVATIVE | DOWN | DOWN_BLOCK_NQ | 28 | 1 | 0 | 4 | 8 |
| T06_DOWN_LIGHT_BLOCK | DOWN_IAE_BALANCED | DOWN | DOWN_BLOCK_NQ | 28 | 1 | 2 | 4 | 8 |
| T07_DOWN_PEAK_PRIORITY | DOWN_PEAK_PRIORITY | DOWN | DOWN_BLOCK_NQ | 28 | 1 | 4 | 2 | 3 |
| T08_DOWN_STRONG_BLOCK | DOWN_IAE_PRIORITY | DOWN | DOWN_BLOCK_NQ | 28 | 1 | 4 | 4 | 8 |
| T09_FALLBACK | FALLBACK | BOTH | BASELINE | 46 | 1 | 0 | 0 | 0 |
