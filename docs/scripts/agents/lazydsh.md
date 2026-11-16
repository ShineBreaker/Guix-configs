# lazydsh — 独立 TUI（`dsh tui` 的承载体）

lazydsh 是自带 DSH 内核的独立终端 UI（npm 包 `lazydsh`，基于 pi），**不是** DSH 插件。2026-11 起由 `dsh tui` 调用，取代原先作为 profile 插件、与 DSH 本体版本强绑定而时常打不开的 dsh-tui。

- **源码**：`dotfiles/mutable/agents/lazydsh/.local/share/agents/lazydsh/`（`package.json` + `pnpm-workspace.yaml`，精确版本 `lazydsh@0.1.1`）
- **安装树**：`~/.local/share/agents/lazydsh/`（`$AGENTS_ROOT/lazydsh`，与 `dsh` 本体同层，pnpm 管理）
- **入口**：无独立 `~/.local/bin` 文件，一包一入口规则下挂靠 `dsh tui`（`.local/libexec/dsh-tui` 直接 `exec node_modules/.bin/lazydsh`）

## 安装 / 首装

```bash
blue stow agents/lazydsh                            # 部署（no-folding，软链 manifest）
cd ~/.local/share/agents/lazydsh && pnpm install    # 首装依赖树
```

`pnpm-workspace.yaml` 两个必读项：`minimumReleaseAge: 0`——lazydsh 处于预览期日更，pnpm 12 默认 24h 供应链冷却会把它静默排除出解析；`allowBuilds` 批准 koffi / node-pty / protobufjs / `@google/genai` / `@deepseek-ai/dsh-subprocess-local` 的原生构建（不批则装得上但跑不了）。

## 与 DSH home 的关系

共享 `~/.local/share/dsh`（`--home` 默认即此）：凭据、sessions、automations 数据通用。lazydsh 自带 `@deepseek-ai/dsh-* 0.2.2-rc.2` 内核，**不依赖**本机 DSH 主包版本；provider 原生支持 `deepseek-official`、`opencode-go` 等（不需要 dsh-opencode-go 插件）。

**与 dsh-tui 的差别**：lazydsh 只带 TUI 核心，**不加载** web 侧那套插件——agenote 记忆注入、gate 护栏、IM、automations 等均不在 TUI 内（这些跑在 `dsh web` 侧）。TUI 定位为偶尔接管会话的轻量入口。

## 验证

```bash
dsh tui --help        # 打印 lazydsh usage
dsh tui --list        # boot 内核并列出 provider/凭据（exit 0 = 正常）
find ~/.local/share/agents/lazydsh -xtype l   # 无断链
```

## 回退 / 退役

旧 `dsh-tui` profile 与插件未删，`dsh update` 仍维护它。回退：把 `.local/libexec/dsh-tui` 换回旧实现（git 历史可取）。确认不再回退后的退役：`blue stow --delete agents/lazydsh` 并删包，删除已部署的 `~/.local/share/agents/lazydsh`，清理 `dsh-tui` profile（三处同清：dependencies、`dsh.profile.bundles`、workspace 的 `minimumReleaseAgeExclude`）。
