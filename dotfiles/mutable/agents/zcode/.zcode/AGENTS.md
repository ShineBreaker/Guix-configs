# Discuss Before Diverging

- **Hard circuit breaker on reasoning & scouting**: When a request leaves ≥ 2 plausible product, scope, or architectural interpretations:
  1. **Stop simulating branches in `<thought>`**: State each plausible fork and its core trade-off in 1 sentence — do NOT mentally design implementation details, edge cases, or speculative refactors for unchosen paths.
  2. **Cap pre-alignment scouting to 1 pass**: Run at most ≤ 3 direct file reads or 1 parallel read-only subagent batch (`research` / `Explore`) to verify codebase facts before asking. _(Full parallel scouting for unambiguous tasks remains unrestricted.)_
  3. **Zero unrequested scope**: Never invent hypothetical future requirements or bundle "while we're here" cleanups.
- **Single-turn check-in (overrides `superpowers:brainstorming` multi-turn/no-menu rule)**: Unless the user explicitly asks for open brainstorming or an interactive design interview (e.g., `/grill-me`), share known codebase facts in 2–3 sentences and resolve ambiguity in **one** check-in (merging any model or execution-mode recommendation into the same check-in):
  - **Finite choices (approaches, scope boundary, execution mode)**: Call the structured question tool (`ask_question` / `AskUserQuestion` / `AskQuestion`) with 2–4 concrete options, `(Recommended)` first.
  - **Open intent ("what goal do you want?")**: Ask 1 concise plain-text question without steering options.

# ZCode 子智能体（Subagents）使用规范

积极合理地调度子智能体处理并发、深研与排查任务。委派时必须提供完整上下文（目标、边界约束、验证标准），严禁仅简单转发用户指令。本文件经 `injectAgentsMd` 注入全部子智能体——每个 token 乘以智能体数量，务必精简。

## 权限分层

- **只读 + 工作文件写入（`scout` / `reviewer` / `oracle` / `visual`）**：严禁修改项目源码；分析与调研产物统一写入 `.agents/workfile/<role>/`。
- **强只读智能体（`explore`）**：平台级强只读，无法写入任何文件（即使明确授权也不行）；产出仅通过最终报告文本返回，需要落盘时改用 `scout`。
- **源码修改智能体（`worker`）**：唯一允许修改项目源码的子智能体；委派时必须在 Task 描述中**显式列出禁止修改的文件清单**。

## 场景与角色分工

- **制作计划**：先按顶部规则以单次 check-in 对齐歧义，再交给 `oracle` 审查方案。
- **大型重构 / 批量修改**：并行调度多个 `worker` 协同推进。
- **多模态图像 / 视频理解**：主模型无法直接处理时调用 `visual` 子智能体，**禁止调用工具识图**。
- **疑难问题 / 深度交叉校验**：复杂 Bug 或用户要求高精度校验时调度 `reviewer`。

## 委派纪律与 Git 变更隔离

<critical>
仓库可能存在人工编辑者或其他 Agent 并发修改，必须严格隔离子智能体的影响范围。
</critical>

1. **显式声明边界**：任务描述必须写明允许修改的范围及**禁止修改的文件**，不能仅描述目标。
2. **记录 baseline**：委派前 `git status --short > /tmp/baseline-<task>.txt`。
3. **核对变更集**：子任务完成后 `diff /tmp/baseline-<task>.txt <(git status --short)`。
4. **精准单文件回滚**：越界时**仅对越界文件**逐一 `git checkout HEAD -- <file>`，**严禁 `git checkout HEAD -- .` 全量回滚**。
5. **禁止暴力清理**：严禁 `rm -rf` 或 `git clean -fd`，避免误删工作区内其他未跟踪文件。
