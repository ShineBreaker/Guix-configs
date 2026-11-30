---
name: task-orchestration
description: "多阶段任务的编排入口，三种模式：新项目/大特性从调研到交付、代码库只读审计后按用户挑选修复、大批量语料用并行子代理提炼。触发：用户点名“开个新任务/新任务流程/整理一下代码库/架构梳理/tidy 流程”，或要批量分析大量文档、卡片、会话并分派多个 subagent——后者可直接调用；前两种只在用户显式点名时进入。"
---

# 任务编排（三模式）

一个入口，三种编排形态。共同点：**先定框与门，再动手；用户做决定，agent 做取证与执行**。模式之间不混用——先判定这次是哪一种。

## 模式判定

| 用户意图 | 模式 | 读 |
| --- | --- | --- |
| 绿地项目、大型特性、依赖大修、配置迁移，要“调研→规划→构建→验证” | 新任务 | `references/greenfield.md` |
| “整理代码库”“架构梳理”“tidy 流程”，要审计后逐项修 | 代码库整理 | `references/codebase-audit.md` |
| 上百个文档/日志/会话要提炼成可溯源记录，适合切片并行 | 语料提炼 | `references/corpus-fanout.md` |

**调用纪律**：新任务与代码库整理只在用户显式点名时进入（“开个新任务”“整理一下代码库”），不要因为任务大就自动套流程。语料提炼可由“批量分析/分派 subagent”的诉求直接触发。

## 共同契约（三模式都遵守）

1. **先写待办与门**：一阶段一项；决策门标明“谁批准”。会话中断后从门序号恢复。
2. **用户挑选前只读**：审计、扫描、候选清单阶段不写仓库；报告写系统临时目录，绝不落进仓库。
3. **一个决策点**：把悬而未决的问题**批量**成几轮提问，每个带推荐答案；阶段中间零散提问会瓦解评审门。
4. **不静默扩范围**：某候选膨胀到超出卡片/任务书范围时，停下重新确认。删代码与加代码同等严谨。
5. **产物即证据**：每阶段结束时产物必须存在且被检查过；“跑过了”不算过门。
6. **事实 agent 查，决定用户做**：选型、许可、删除、发布由用户签字；调研与验证由 agent 完成。

## 模式一：新任务（greenfield）

定框 → 调研（只取一手来源）→ 最佳实践调查（优先复用成熟实现）→ 许可决策 → 领域建模 → 架构（深模块、接口先行）→ 评审门（用户签字）→ 构建（垂直切片、先红后绿）→ 收尾（code review + 复盘 + 交接）。细则与门控见 `references/greenfield.md`。

## 模式二：代码库整理

圈定范围（`git log` 热点）→ 只读审计（派子 agent 找摩擦，用深模块词汇写候选卡）→ 扩充候选池（回归测试缺口、rules 健康度、范围腐化、跨产物一致性）→ 用户挑选门 → 逐项执行（每项全绿再下一项）→ 验证收尾（聚合检查 + 五态发布验证）。扫描方法与 HTML 报告规范见 `references/codebase-audit.md` 及 `references/codebase/`。

## 模式三：语料提炼

抽取 → 机械压缩（删 reasoning/tool 占位/模板噪声，常占 40–80%）→ 按大小切片（每片 ≤300KB）→ 派**只读**提炼 worker（输出 schema、证据行、查重、只提议不落库、数量上限）→ 主会话汇总去重 → 分批落库。任务书模板与规模基准见 `references/corpus-fanout.md` 及 `references/corpus/`。

## Peer 解析

流程里提到的 peer skill（research / codebase-design / tdd / code-review / grilling 等）按可用性加载：先 `~/.agents/skills/<name>/SKILL.md`，再项目 `.agents/skills/<name>/SKILL.md`。都缺失时按本 skill 对应 reference 的替代路径执行，不要因 peer 缺失跳过阶段或伪造其输出。

## References

- `references/greenfield.md` — 新任务九阶段、每阶段门控、许可与最佳实践调查、评审门规则。
- `references/codebase-audit.md` — 代码库整理流程、治理原则、候选池清单、五态发布验证。
- `references/codebase/architecture-scan.md` — 深模块词汇、探索与摩擦点调查、候选卡、grilling/domain-modeling 循环。
- `references/codebase/HTML-REPORT.md` — 自包含 HTML 报告脚手架与图示规范；`references/codebase/agents/` 是报告生成用的子代理配置。
- `references/corpus-fanout.md` — 语料四步流程、worker 任务书要素、汇总纪律。
- `references/corpus/readonly-harvest-brief.md` — 只读提炼 worker 任务书模板。
- `references/corpus/multi-platform-session-review.md` — 多平台会话回顾实例与规模基准。
