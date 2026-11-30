---
name: emacs
description: "GNU Emacs 的配置、重构与 Emacs Lisp 编写：init.el/early-init 启动优化、use-package、模块组织、which-key 键位、外部工具集成、doom/spacemacs 选型、配置审计，以及按社区风格写/审 .el（命名、docstring、宏、byte-compile 干净）。触发：配置 Emacs / emacs 启动太慢 / init.el 怎么组织 / which-key 分类 / 写 Emacs Lisp / 审 elisp 代码 / doom vs spacemacs——任一出现即调用。"
---

# Emacs 配置与 Emacs Lisp

配置与代码是同一件事的两面：配置决定加载什么，代码决定加载后怎么跑。先判断用户在哪一面，再进对应分支。

## 决策树

```
你要做什么?
├─ 从零写 init.el / 加包
│   → references/A-startup-and-packages.md（early-init 模板、vanilla use-package）
├─ 启动变慢
│   → references/A-startup-and-packages.md（瓶颈定位、GC/文件名 handler、defer）
├─ init.el 超过 500 行、开始混乱
│   → references/D-modules-and-architecture.md（模块化迁移 6 步）；骨架 assets/doom-module-template/
├─ 选 doom / spacemacs / 自建 / chemacs / literate
│   → references/D-modules-and-architecture.md（对比与迁移成本）
├─ 键位、which-key、UI、workspace 乱
│   → references/B-keybinds-ui-workspaces.md（12 条规则与可发现性陷阱）
├─ 接外部工具（ripgrep、LSP、vterm、pdf-tools…）
│   → references/C-external-tools.md（工具-场景对应表）
├─ 审计现有配置
│   → references/audit-and-refactor.md + assets/audit-checklist.md（40 条）
├─ 写 / 审 Emacs Lisp（新包、major/minor mode、重构）
│   → references/elisp-style.md（布局、命名、宏、docstring、编译干净）
│   → references/elisp-quick-reference.md（文件头、常见惯用法速查）
│   → assets/elisp-examples/（library / major / minor / package 模板）
└─ 写完 .el 怎么验证
    → references/E-validating-elisp.md + scripts/（compile / reload / ERT / 清 .elc）
```

## 核心原则（doom / spacemacs 共同范式）

1. **early-init.el 是真正的主入口**——唯一的零负担优化窗口。
2. **启动期不要“知道”任何不需要立即用的包**——`:defer` / `:hook` / `:mode` / `:bind`。
3. **用“等待时机”代替“全部加载”**——`doom-first-input-hook` / `doom-first-file-hook` / `doom-first-buffer-hook`。
4. **用宏把范式固化成 DSL**——`package!` / `use-package!` / `map!`。
5. **按功能单元组织包，不按字母排序**——`modules/<category>/<module>/`。

完整原则与源码佐证见 `references/principles.md`。

## 高频反模式

| 反模式 | 修复 |
| --- | --- |
| agent 自己数括号 | `check-parens` / `scripts/elisp-compile.sh` |
| `:init` 里调包内函数 | 挪到 `:config` |
| `which-key-mode` 写在 init.el 顶层 | 挂 `doom-first-input` |
| 不区分 early-init / init | 拆成启动期与主配置两文件 |
| 主题在 init.el 里直接 `load-theme` | `after-init-hook` / `doom-after-init-hook` |
| 键位用 `global-set-key` / `define-key` 混搭 | 统一 `map!` 或 `general-def` |
| elisp 函数/变量无包前缀、私有函数不用 `--` | 按 `references/elisp-style.md` 命名 |
| docstring 首行不是完整句、不写参数 | 首行陈述契约，参数用大写名 |

## 验证纪律

- **不要靠肉眼数括号**：`scripts/elisp-compile.sh <file>` 做单文件 byte-compile 并清理产物；`scripts/run-tests.sh` 跑 ERT 并以失败数作退出码。
- 改运行中的配置用 `scripts/elisp-reload.sh` 走 `emacsclient`，不要重启整个 daemon 来“看看”。
- 脚本依赖 `EMACS_CONFIG_LOAD_PATH` / `EMACS_TEST_DIR` / `EMACSCLIENT_EXECUTABLE`；用法见 `scripts/README.md`。
- 配置改完要说明生效方式：重启 Emacs、`eval-buffer`，还是 `emacsclient -e`。

## References

- `references/A-startup-and-packages.md` — 启动优化与包管理（最厚，先按问题定位再读）。
- `references/B-keybinds-ui-workspaces.md` — 键位、which-key、UI、workspace。
- `references/C-external-tools.md` — 外部工具与 LSP 集成。
- `references/D-modules-and-architecture.md` — doom/spacemacs/自建架构对比与迁移。
- `references/audit-and-refactor.md` — 五维审查、重构路径、回归验证。
- `references/E-validating-elisp.md` — byte-compile / reload / ERT 的正确姿势。
- `references/elisp-style.md` — Emacs Lisp 社区风格指南（Bozhidar Batsov）：布局、命名、宏、docstring、autoload。
- `references/elisp-quick-reference.md` — 文件头与常见模式速查。
- `assets/` — 审计清单、doom 模块骨架、early-init 片段、use-package 模式、elisp 示例。
- `scripts/` — compile / reload / ERT / 清 .elc 包装脚本。
