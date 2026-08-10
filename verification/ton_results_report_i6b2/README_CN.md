# i6B-2 Ton 研究结果报告

本目录只读取冻结的 i6A、i6B-0、i6B-1 正式证据。`capture_representative_waveforms_i6b2.m`
仅补跑少量代表性 Vivado/xsim 联合仿真以保存真实波形，不修改发布模型、RTL、冻结参数或历史证据。

执行入口：

```matlab
addpath('verification/ton_results_report_i6b2');
capture_representative_waveforms_i6b2;
generate_ton_research_results_i6b2;
```
