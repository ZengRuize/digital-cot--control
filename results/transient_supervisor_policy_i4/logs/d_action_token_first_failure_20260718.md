# D 动作 token 首次执行失败证据

- 阶段：D / `build_action_token_library_i4`
- 保护门控：A0 PASS，model/rtl/i1/i2/i3 规范树差异均为 0
- 失败位置：`writeDerivation`，原第 370 行
- MATLAB 标识：无法执行赋值，因为左侧和右侧的元素数目不同
- 根因：两段 string 使用方括号拼接后形成 1×2 string 数组
- 科学数据状态：token CSV/JSON 已产生，但总报告保持 `STARTED_PENDING`，未宣布 PASS
- 处置：仅修正 Markdown 字符串拼接并使用相同内容寻址 run key 重跑；不删除本证据
