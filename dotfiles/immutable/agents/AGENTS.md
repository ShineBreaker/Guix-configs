# Agent 共享基础设施

本目录部署到 `~/.agents/`，是 Agent 运行时会话启动注入的 **Context** 源码。工具调用的 rm 拦截由 magpie 网关中间件承担（见 `dotfiles/mutable/agents/.agents/magpie-rm-guard.middleware.js`）。

## 目录结构

<!-- structor:begin depth=2 -->

<!-- 此树形目录由 structor 自动生成，请勿手动编辑。 -->

```
agents/
├── .agents/
│   ├── context/
│   └── context-select.sh
└── .gitignore
```

<!-- /structor -->

## 关键约定

### 两套系统的归位判据

Context、Skills 正交，同一条规则只应维护在一处：

| 系统        | 介入时机       | 负责范围                            | 内容源                                                      | 改后生效                |
| ----------- | -------------- | ----------------------------------- | ----------------------------------------------------------- | ----------------------- |
| **Context** | 会话启动时注入 | 通用与领域工作原则（靠 agent 自律） | `.agents/context/` + `context-select.sh`                    | `guix-center home`      |
| **Skills**  | 会话中按需加载 | 操作手册与工作流（查阅执行）        | mutable 包 `dotfiles/mutable/agents/skills/`（askill 管理） | Stow 直链，改源即时生效 |

操作说明与背景知识进对应 Skill 或仓库 `AGENTS.md`，不复制进 Context。rm 拦截是 magpie 网关中间件，不在本目录。

### Context — 会话上下文注入

`context-select.sh` 决策注入 `.agents/context/` 下三层：`00-core.md` 为跨领域通用原则（各端恒定注入）、`INDEX.md` 为领域路由表（指引 agent 何时读哪个领域文件）、`domains/<name>.md` 为领域专属原则（按门控条件按需注入，如 `coding` 仅在 Git 仓库内注入）。

维护操作：改通用原则编辑 `00-core.md`（`core` 与 `INDEX` 合计须 ≤5500 字符，超限即精简）；新增领域文件则依次在 `domains/<name>.md` 建文件、在 `context-select.sh` 映射表加门控规则、在 `INDEX.md` 加 `<domain>` 路由条目；一致性自检跑 `context-select.sh --check`（检测文件引用完整性与 INDEX 和 `domains/` 的一致性）；本地调试设 `CONTEXT_DIR` 与 `CONTEXT_SELECT_BIN` 指向仓库源码，可在 `guix-center home` 部署前跑通全链路。

注入决策与各端钩子协议见 `docs/scripts/agents/context-select.md`。

### Skills — 声明式技能管理（askill）

`askill` CLI（`~/.local/bin/askill`）与第三方 Skill 的版本锁 `skills-lock.json` 都由 mutable 包 `dotfiles/mutable/agents/skills/` 直链部署，改源即时生效；工作区 `~/.agents/skills/` 的版本冻结由 Git 提交保证。常用命令 `askill add <repo> -s <name>` / `update` / `install` / `remove` / `list`；自建技能直接在 `~/.agents/skills/` 下维护，不经 `askill` 锁管理。

## 修改与生效

- **Context 的源在本目录（immutable）**：改后必须 `guix-center home` 重建（部署进 Store 只读副本）才会用上新版本。
- **magpie 网关中间件（rm 拦截、上下文注入）** 在 mutable 包 `dotfiles/mutable/agents/.agents/` 里，经 Stow 直链到 `~/.agents/`，改源即时生效；启用项登记在 `~/.config/magpie/plugins.json`。
