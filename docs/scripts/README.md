<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# 脚本文档索引

## 操作指南（非脚本手册）

- [stow.md](repo/stow.md) — mutable 包的部署、重建、撤销与新增包骨架
- [new-pnpm-agent.md](agents/new-pnpm-agent.md) — 新增 pnpm 系 agent 的完整配方

本仓库自研脚本的手册索引。编写与维护规范（注释与文档的分工、单篇模板、同族归并规则、排版要求）：[`CONVENTIONS.md`](repo/CONVENTIONS.md)。

同一族同构脚本合并为一篇，族文档用 `## <脚本名>` 分节；脚本头注释的文档指针相应写成 `docs/scripts/<分组>/<族文档>.md §<脚本名>`。

## 仓库工具

部署与仓库维护命令由 `guix-center` 提供：原生命令见 `guix-center list`，仓库维护动作是 `guix-center/plugins/` 下的插件脚本。下表是这些命令最终调用、或可独立运行的仓库脚本。

| 脚本                                                              | 源码                                     | 部署                      | 手册                                                      |
| ----------------------------------------------------------------- | ---------------------------------------- | ------------------------- | --------------------------------------------------------- |
| build-image.scm                                                   | `tools/build-image.scm`                  | 不部署                    | [build-image.md](repo/build-image.md)                     |
| doc-format.sh                                                     | `tools/doc-format.sh`                    | 不部署（format 编排）     | [doc-format.md](repo/doc-format.md)                       |
| doc-punct.py                                                      | `tools/doc-punct.py`                     | 不部署（format 标点一级） | [doc-punct.md](repo/doc-punct.md)                         |
| check-scheme-comments.py                                          | `tools/check-scheme-comments.py`         | 不部署（手动执行）        | [check-scheme-comments.md](repo/check-scheme-comments.md) |
| xdg-migrate.sh                                                    | `tools/xdg-migrate.sh`                   | 不部署（手动执行）        | [xdg-migrate.md](repo/xdg-migrate.md)                     |
| toolbox                                                           | `dotfiles/mutable/tools/toolbox/.local/` | mutable                   | [toolbox.md](repo/toolbox.md)                             |
| apply.scm                                                         | 仓库根                                   | 不部署（仓库内直接运行）  | [emergency-apply.md](../operations/emergency-apply.md)    |
| guix-center 插件（submodules、repo-tools、`_lib/plugin-runtime`） | `guix-center/plugins/`                   | 仓库插件，随仓库走        | [guix-center-plugins.md](repo/guix-center-plugins.md)     |
| guix-center 插件（mutable-stow）                                  | `guix-center/plugins/mutable-stow/`      | 仓库插件，随仓库走        | [stow.md](repo/stow.md)                                   |

## agent 入口（`~/.local/bin`）

| 脚本   | 源码                                         | 部署    | 手册                          |
| ------ | -------------------------------------------- | ------- | ----------------------------- |
| askill | `dotfiles/mutable/agents/skills/.local/bin/` | mutable | [askill.md](agents/askill.md) |

> `dsh` 由 Guix 包 `deepseek-harness-desktop-bin` 提供，`~/.local/bin/dsh` 是该应用的生成 shim，不在仓库纳管范围内。

## agent 闸门与钩子

| 脚本                          | 源码                                 | 部署                                              | 手册                                          |
| ----------------------------- | ------------------------------------ | ------------------------------------------------- | --------------------------------------------- |
| gate-core.sh + anchors-lib.sh | `dotfiles/immutable/agents/.agents/` | immutable → `~/.agents/`（须 `guix-center home`） | [gate-core.md](agents/gate-core.md)           |
| context-select.sh             | 同上                                 | 同上                                              | [context-select.md](agents/context-select.md) |

## Git 钩子

| 脚本                             | 源码                                              | 部署                                                     | 手册                              |
| -------------------------------- | ------------------------------------------------- | -------------------------------------------------------- | --------------------------------- |
| commit-msg                       | `dotfiles/immutable/utilities/.config/git/hooks/` | immutable → `~/.config/git/hooks/`（`guix-center home`） | [git-hooks.md](repo/git-hooks.md) |
| forward-to-repo-hook + 具名 stub | 同上                                              | 同上                                                     | 同上                              |

## 终端：fish

| 脚本                                                                        | 源码                                                    | 部署                               | 手册                                                 |
| --------------------------------------------------------------------------- | ------------------------------------------------------- | ---------------------------------- | ---------------------------------------------------- |
| 自定义函数（run/retry/screen-off/git-resign/java_tools（jdk·jbuild·jrun）） | `dotfiles/immutable/terminal/.config/fish/functions/`   | immutable（须 `guix-center home`） | [fish-functions.md](terminal/fish-functions.md)      |
| denv                                                                        | 同上                                                    | 同上                               | [denv.md](terminal/denv.md)                          |
| conf.d/*.fish（10 个启动碎片）                                              | `dotfiles/immutable/terminal/.config/fish/conf.d/`      | 同上                               | [fish-conf-d.md](terminal/fish-conf-d.md)            |
| completions/*.fish（17 个补全）                                             | `dotfiles/immutable/terminal/.config/fish/completions/` | 同上                               | [fish-completions.md](terminal/fish-completions.md)  |
| livecd fish_greeting / fish_prompt                                          | `files/livecd/.config/fish/functions/`                  | Live ISO 内经 `local-file` 引用    | [misc-scripts.md](desktop/misc-scripts.md) §Live ISO |

## 主题

| 脚本                                                                       | 源码                                                   | 部署                               | 手册                                         |
| -------------------------------------------------------------------------- | ------------------------------------------------------ | ---------------------------------- | -------------------------------------------- |
| `{dark,light}-mode.d/0-apply-theme.sh` + theme-common.sh + nosd-portal-run | `dotfiles/immutable/nosdshell/.local/{libexec,share}/` | immutable → mode.d / dbus services | [darkman-theme.md](desktop/darkman-theme.md) |
| set-theme.sh                                                               | `dotfiles/immutable/nosdshell/.config/darkman/script/` | immutable                          | [set-theme.md](desktop/set-theme.md)         |

## 桌面与系统零散脚本

niri 窗口切换与面板、非 NixOS GPU 链接、KeePassXC 凭据、ALSA 解静音兜底、只读家目录体检、Live ISO 的 fish 载荷合成一篇：[misc-scripts.md](desktop/misc-scripts.md)。全部在 `dotfiles/immutable/`，改源后须 `guix-center home`。
`niri-session-launch` 与 `graphical-session-watch` 位于 `files/scripts/`，经 gexp 以 store 路径引用，分别是 greetd 的会话命令与 `graphical-session` 闸门的监视进程（会话环境模型见该篇首节）：[niri-session-launch.md](desktop/niri-session-launch.md)。


`winapps-watchdog` 位于 `dotfiles/immutable/utilities/.local/bin/`，由 Home Shepherd 服务启动，负责探测 WinApps guest 并在冻结时执行 NMI / `system_reset`；改源后须 `guix-center home`。

mutable 侧另有 `hotspot`（WiFi 热点启停，仅 2.4G（AP 与 STA 同信道），客户端流量走 FlClash TUN 代理；`guix-center mutable-stow deploy package=tools/hotspot`，改源即生效）：[hotspot.md](desktop/hotspot.md)。

## emacs

Emacs 配置为 UniEmacs 子模块（`dotfiles/mutable/emacs/.config/emacs/`，mutable stow 包，保存即生效）；插件包由本仓库 `packages/home-*.scm` 的 emacs 包集合经 Guix home 提供。配置工作手册见子模块内的 `AGENTS.md`。

## 专题手册（不在本目录）

| 主题                                        | 手册                                                                     |
| ------------------------------------------- | ------------------------------------------------------------------------ |
| 应急部署与纯手动命令序列                    | [`docs/operations/emergency-apply.md`](../operations/emergency-apply.md) |
| Live ISO 自主打包                           | [`docs/operations/iso-build.md`](../operations/iso-build.md)             |
| Chroot 救援（tmpfs 根 + LUKS + Btrfs 子卷） | [`docs/operations/rescue-chroot.md`](../operations/rescue-chroot.md)     |
| 加密入仓配置管理                            | [`docs/systems/secrets.md`](../systems/secrets.md)                       |

## 子模块

`tools/linux-setup/` 为子模块，文档在其自身 `docs/`（保持子模块自包含）：索引见 [`tools/linux-setup/docs/README.md`](../../tools/linux-setup/docs/README.md)（justfile 全 recipe、六个 scripts/ 脚本、AI 容器专题）。其余子模块的文档同理，父仓库索引链接过去，不复制内容。
