# agents/pi — Pi 编码 Agent 配置

Pi 本体由系统提供，本包只托管 `~/.config/pi/` 配置层，经 GNU Stow 逐文件软链（`--no-folding`），改源即时生效。

## 布局

| 路径                                                                                                            | 说明                                                            |
| --------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------- |
| `.config/pi/settings.json`                                                                                      | 供应商/模型与扩展包清单真源                                     |
| `.config/pi/models.json` / `mcp.json` / `keybindings.json` / `pi-lsp.json` / `plannotator.json` / `sol-pi.json` | 各能力配置                                                      |
| `.config/pi/APPEND_SYSTEM.md`                                                                                   | 系统提示词补充                                                  |
| `.config/pi/extensions/<name>/index.ts`                                                                         | 自建扩展软链，指向 `../agents/extensions/<name>/index.ts`       |
| `.config/pi/npm/`                                                                                               | pi 安装扩展用的 pnpm 项目；lockfile 留痕，`node_modules` 不入源 |

## 约束

- 本包不放 `~/.local/bin` 入口：pi 与 ACP 入口由系统提供，本地 wrapper 会遮蔽系统版本。
- 扩展清单以 `settings.json` 的 `packages` 为准，第三方扩展一律用 `npm:` / `git:` 声明（如 `git:github.com/ShineBreaker/pi-ui`），由 pi 安装到 `~/.config/pi/npm/`，不往本包加子模块。
- 自建扩展源码在 `dotfiles/mutable/agents/extensions/<name>/`（无 `.stow-package` 标记，不单独部署），配置侧用相对软链引用；改动后跑 `blue stow --restow agents/pi`。
- 目录类环境变量在 `source/config.org` 的 `xdg-basedir-env-vars` 块声明：`PI_CODING_AGENT_DIR=$XDG_CONFIG_HOME/pi`、`PI_CODING_AGENT_SESSION_DIR=$XDG_STATE_HOME/pi/sessions`、`CONTEXT_MODE_DIR=$XDG_STATE_HOME/pi/context-mode`。`PI_PACKAGE_DIR` 指 store 里的只读资源，不由 Home 层覆盖。

## 验证

`blue stow --restow agents/pi` 后，`~/.config/pi/settings.json` 应是指向本包的软链；`pi --version` 走系统命令，启动无扩展加载错误。
