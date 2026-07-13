# 四相 DCOT 理论验证报告

- 仓库版本：`1.0.1`
- 验证基线：`v1.0.0`
- 分支：`research/theory-validation-i1`
- 基线提交：`f6d703d342f0749e9976326a6414f1500d83e27d`
- 开始时间：`2026-07-13T09:41:55+08:00`
- 当前状态：**FAIL**
- 阶段 A 基线复现：**PASS**
- 发布 `model/`、`rtl/` 冻结基线/暂存/未跟踪审计：**PASS**

## 冻结语义

`TON_COUNT_MAX=44` 的实际 Q 高为 **46 拍**；`MIN_OFF_TICKS=20` 的实际最短 Q 低为 **21 拍**。本套件不把它们改写为 45/20 拍。
研究范围声明：本轮未加入器件/ADC/延迟/温度失配、随机噪声、老化、Monte Carlo、PVT 或 AI，也未重调 VREF、增益、阈值、OCP 或负载轨迹。
自动 Git 审计确认发布 `model/`、`rtl/` 相对冻结提交 `f6d703d342f0749e9976326a6414f1500d83e27d` 无跟踪、暂存或未跟踪差异；因此本分支未持久化控制重调或 `.slx` 变更。

## 七项子验证与统一入口

| 项目 | 类型 | 状态 | 耗时/s | 第一失败 |
|---|---|---:|---:|---|
| Q 时序 | 逻辑精确 | PASS | 20.654 | - |
| 事件频率 | 逻辑精确 | PASS | 92.571 | - |
| 相位槽位 | 逻辑精确 | PASS | 3.299 | - |
| 累积面积 | 逻辑精确 | PASS | 4.172 | - |
| 模式边界 | 物理理论 | PASS | 592.736 | - |
| DCM 电荷 | 物理理论 | PASS | 1.479 | - |
| CCM FRF | 物理理论 | FAIL | 0.184 | CCM FRF cached validation failed: load=50_A,f=500_Hz,reasons=data_quality+ci_not_converged+magnitude |
| 统一入口 | 编排/回归 | FAIL | 1152.806 | CCM FRF cached validation failed: load=50_A,f=500_Hz,reasons=data_quality+ci_not_converged+magnitude |

## 关键测量结果

- Q 时序：正常高电平 `46` 拍，最短合法低电平 `21` 拍；定向原生/RTL mismatch `0`，完整核 mismatch `0`。
- 事件频率：`151` 个 M 工况，更新拍误差 `0`，周期拍误差 `0`，最大浮点频率误差 `1.16415e-10 Hz`。
- 相位槽：相序 `4→3→2→1`，Mp 最大误差 `0`，Sp 最大误差 `0`，最大槽宽差 `1`。
- 累积面积：记录 `21895` 次 S4 更新、`604` 个四阈值越过；阈值序号误差 `0`，满阈值清零延迟 `2…2` 拍。
- 模式边界：46 拍逻辑理想值 `21.0833 A`，10 ns 死区感知值 `19.9833 A`；最高 DCM `17.5 A`，最低 CCM `20 A`。
- DCM 电荷：`6` 个负载工况、`2108` 个逐脉冲积分；最大 `|Iout-Σfiqpi|=0.00438831 A`。
- CCM FRF：完成 `40/40` 个逐频单音工况；连续模型有效前缀 `0 kHz`；首次模型/质量失败：`load=50_A,f=500_Hz,reasons=data_quality+ci_not_converged+magnitude`。

## 运行命令

1. `pwsh -NoProfile -File "C:\Users\zengruize\Documents\design\verification\theory\run_q_timing_rtl.ps1"` — PASS
2. `matlab -batch "addpath('verification/theory'); validate_q_timing();"` — PASS
3. `matlab -batch "addpath('verification/theory'); validate_event_frequency();"` — PASS
4. `matlab -batch "addpath('verification/theory'); validate_phase_slots();"` — PASS
5. `matlab -batch "addpath('verification/theory'); validate_accumulated_area();"` — PASS
6. `matlab -batch "addpath('verification/theory'); validate_mode_boundary();"` — PASS
7. `matlab -batch "addpath('verification/theory'); validate_dcm_charge();"` — PASS
8. `matlab -batch "addpath('verification/theory'); validate_ccm_frf();"` — FAIL
9. `pwsh -NoProfile -File "C:\Users\zengruize\Documents\design\verification\run_full_regression.ps1"` — PASS

## 第一处失败

- 阶段：`ccm_frf`
- 位置：`verification/theory/validate_ccm_frf.m`
- 信息：CCM FRF cached validation failed: load=50_A,f=500_Hz,reasons=data_quality+ci_not_converged+magnitude

## 最终完整回归

- 状态：**PASS**
- `NATIVE_RTL_TOTAL_MISMATCH=0`
- `NATIVE_RTL_UNKNOWN_COUNT=0`
- `JOINT_COSIM_TOTAL_MISMATCH=0`
- `JOINT_COSIM_UNKNOWN_COUNT=0`
- `AB_Q_MISMATCH=0`
- `AB_MAX_DV_MV=0`
- `FINAL_MODEL_AUDIT_PASS=1`
- `FULL_REGRESSION_PASS=1`
- `AB_INTERNAL_MISMATCH=0`
- `AB_MAX_DI_A=0`
- `AB_JSON_PASS=1`

## 尚未解决问题

见“第一处失败”；失败证据已保留，未通过重新调参或删除日志规避。
