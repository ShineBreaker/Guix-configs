---
name: trustworthy-verification
description: "让验证结果可信：调试误报 RED/GREEN 的监控/审计脚本，修复或评估验证 harness（冒烟、编译、lint、截图场景），判断失败属于 harness 还是产品。触发：红绿灯结果不可信 / 监控脚本误报漏报 / verify 套件坏了 / 全绿但心里没底 / 写冒烟或 lint 脚本 / 截图与日志矛盾——任一出现即调用。"
---

# 可信验证（监控脚本与 harness）

验证的第一原则：**一个没有交叉验证过的结果不是证据，只是输出。** 本 skill 处理两个方向的失真：脚本误报（false RED）与验证根本没跑（false GREEN）。先判断是哪一类，再修。

## 先定位失真方向

| 现象 | 大概率 | 下一步 |
| --- | --- | --- |
| 数字"感觉不对"、忽红忽绿、同一输入两次结果不同 | 解析器/计数 bug（false RED） | 读 `references/monitoring.md` 的三种失败模式 |
| 全绿但用户看到的仍是坏 | harness 没真正执行（false GREEN） | 读 `references/harness.md` 的 sentinel/seed/退出码章节 |
| 失败点落在产品代码，但改 harness 后症状消失 | harness 问题被当成产品缺陷 | 先复现修正后的 harness，再下产品结论 |
| 截图/产物看起来对，但关键状态没变 | 比较帧无效或 seed 未落地 | 量化 diff + 读运行后写出的配置 |

## 共同规则（两个方向都适用）

1. **先证明验证执行了，再相信结果。** 退出码可能被 wrapper 吞掉（Guix 的 guile wrapper 一律返回 0）；在输出里放 sentinel 行并 grep，比 `cmd || fail` 可靠。
2. **用独立来源交叉验证。** 脚本数 vs `grep -c`，日志结论 vs 产物内容，截图 vs 运行后落盘的 settings。偏差超过 ±10% 先怀疑脚本，不要先报红。
3. **读产物，不读过程日志。** "渲染完成"只证明进程启动；读运行后实际写出的配置/PNG/数据库，才能证明 seed 或修复被消费。
4. **区分四类结论**：产品缺陷 / 环境噪声 / harness 缺陷 / 暂不可判定。每一类都要写归因证据；"看起来好了"不是结论。
5. **数量化。** A/B 对比给 changed %、bbox、像素数；只给"两张图不一样"等于没测。
6. **守卫要对已知阳性输入验证。** 只在"一切干净"的数据上跑过的清理脚本，可能守卫是反的。用必须触发它的 fixture 测一次。
7. **删除类脚本默认 dry-run**，删除走可恢复的 sink（`trash-put`），并给显式 opt-in。
8. **测量边界要说明。** A 宿主的会话日志测不到 B 宿主的技能调用；日志还在写入时读到的是时间切片，报告前重读完整日志。

## 常见假象

- 同一份数据上，宽解析器在标准解析器之前运行，把合法内容剥掉 → 假红。
- 把"每行"当"每事件"、把"总数"当"唯一数" → 计数放大。
- 场景列表与 brief 不一致：brief 里的场景不在脚本里，就是没跑，不是"未验证"。
- seed 版本落后运行时版本，触发迁移把 seed 改回默认 → 截图是默认态，日志却干净。
- 并行写入者让运行在加载期失败，产出 0 张 PNG；这是 nil-yield，不是产品结论。
- 比较帧本身是 toggle 后的状态，所有变体与 baseline 相同 → 比较从未真正发生。

## 报告纪律

- 先写清 tree 状态（commit、dirty 数）与运行窗口；跨 commit 的旧数字标为不可信，不要与新结果并列。
- 撤回旧结论时**就地改写原句**，不要在下面追加一条更正。
- 失败类要重跑一次再定性；只报告一次的现象不足以归因。
- 给出下一步能复现的最短命令，而不是"再试试"。

## References

- `references/monitoring.md` — 监控/审计脚本的三类失败模式（解析器、计数、交叉验证）、JSONC/日志解析修法、阈值与 excludes 纪律、回归探针。
- `references/parser-bugs-config-audit.md`、`references/parser-bugs-yaml-window.md` — 真实解析器 bug 案例与 fixture 教训。
- `references/cross-validation-probes.sh` — 交叉验证探针样例。
- `references/harness.md` — harness 全流程：场景列表、seed/版本 lockstep、退出码与 sentinel、日志分诊、像素量化、dead-key 四分类、harness 与产品缺陷的归属、复跑与撤回。
- `scripts/verify-active-recent.sh` — 活跃度数据的回归探针模板。
