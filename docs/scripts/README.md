<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# 脚本文档索引

## 操作指南（非脚本手册）

- [stow.md](repo/stow.md) — mutable 包的部署、重建、撤销与新增包骨架
- [new-pnpm-agent.md](agents/new-pnpm-agent.md) — 新增 pnpm 系 agent 的完整配方

本仓库自研脚本的手册索引。编写与维护规范（注释与文档的分工、单篇模板、同族归并规则、排版要求）：[`CONVENTIONS.md`](repo/CONVENTIONS.md)。

同一族同构脚本合并为一篇，族文档用 `## <脚本名>` 分节；脚本头注释的文档指针相应写成 `docs/scripts/<分组>/<族文档>.md §<脚本名>`。

## blue 本体与仓库工具

| 脚本                            | 源码                                     | 部署                      | 手册                                          |
| ------------------------------- | ---------------------------------------- | ------------------------- | --------------------------------------------- |
| blueprint.scm                   | `blueprint.scm`                          | 仓库根（blue 本体加载）   | [blueprint.md](repo/blueprint.md)             |
| bootstrap.sh                    | `tools/bootstrap.sh`                     | 不部署                    | [blue-helpers.md](repo/blue-helpers.md)       |
| build-image.scm                 | `tools/build-image.scm`                  | 不部署                    | [blue-helpers.md](repo/blue-helpers.md)       |
| gen-partial.scm                 | `tools/gen-partial.scm`                  | 不部署                    | [blue-helpers.md](repo/blue-helpers.md)       |
| doc-format.sh                   | `tools/doc-format.sh`                    | 不部署（format 编排）     | [doc-format.md](repo/doc-format.md)           |
| doc-punct.py                    | `tools/doc-punct.py`                     | 不部署（format 标点一级） | [doc-punct.md](repo/doc-punct.md)             |
| block-{list,extract,replace}.el | `tools/`                                 | 不部署（blueprint 调用）  | [org-block-tools.md](repo/org-block-tools.md) |
| toolbox                         | `dotfiles/mutable/tools/toolbox/.local/` | mutable                   | [toolbox.md](repo/toolbox.md)                 |

## agent 入口（`~/.local/bin`）

| 脚本                                 | 源码                                         | 部署    | 手册                          |
| ------------------------------------ | -------------------------------------------- | ------- | ----------------------------- |
| dsh / dsh-web / dsh-update / dsh-tui | `dotfiles/mutable/agents/dsh/.local/`        | mutable | [dsh.md](agents/dsh.md)       |
| askill                               | `dotfiles/mutable/agents/skills/.local/bin/` | mutable | [askill.md](agents/askill.md) |

> `dsh tui` 自 2026-11 起由独立 CLI [lazydsh](agents/lazydsh.md)（stow 包 `agents/lazydsh`，安装树 `~/.local/share/agents/lazydsh`，挂靠 `dsh tui` 无独立入口）承载，不再走 dsh-tui 插件。

## 第三方二进制（`~/.local/bin`）

上游发行、无线仓库源码，手动落盘并按需在 `source/config.org` 声明常驻服务。

| 二进制          | 部署目标                                                                            | 手册                               |
| --------------- | ----------------------------------------------------------------------------------- | ---------------------------------- |
| quicktui-server | `~/.local/bin/` + `~/.config/quicktui-server-v2/`，手动部署（常驻服务未在仓库声明） | [quicktui.md](desktop/quicktui.md) |

## agent 闸门与钩子

| 脚本                          | 源码                                          | 部署                                       | 手册                                          |
| ----------------------------- | --------------------------------------------- | ------------------------------------------ | --------------------------------------------- |
| gate-core.sh + anchors-lib.sh | `dotfiles/immutable/agents/.agents/`          | immutable → `~/.agents/`（须 `blue home`） | [gate-core.md](agents/gate-core.md)           |
| context-select.sh             | 同上                                          | 同上                                       | [context-select.md](agents/context-select.md) |
| zcode hooks（3 个）           | `dotfiles/mutable/agents/zcode/.zcode/hooks/` | mutable → `~/.zcode/hooks/`                | [zcode-hooks.md](agents/zcode-hooks.md)       |

## 终端：fish

| 脚本                                                                        | 源码                                                    | 部署                            | 手册                                                 |
| --------------------------------------------------------------------------- | ------------------------------------------------------- | ------------------------------- | ---------------------------------------------------- |
| 自定义函数（run/retry/screen-off/git-resign/java_tools（jdk·jbuild·jrun）） | `dotfiles/immutable/terminal/.config/fish/functions/`   | immutable（须 `blue home`）     | [fish-functions.md](terminal/fish-functions.md)      |
| denv                                                                        | 同上                                                    | 同上                            | [denv.md](terminal/denv.md)                          |
| conf.d/*.fish（9 个启动碎片）                                               | `dotfiles/immutable/terminal/.config/fish/conf.d/`      | 同上                            | [fish-conf-d.md](terminal/fish-conf-d.md)            |
| completions/*.fish（19 个补全）                                             | `dotfiles/immutable/terminal/.config/fish/completions/` | 同上                            | [fish-completions.md](terminal/fish-completions.md)  |
| livecd fish_greeting / fish_prompt                                          | `source/files/livecd/.config/fish/functions/`           | Live ISO 内经 `local-file` 引用 | [misc-scripts.md](desktop/misc-scripts.md) §Live ISO |

## 终端：zellij

| 脚本         | 源码                                                          | 部署                        | 手册                                              |
| ------------ | ------------------------------------------------------------- | --------------------------- | ------------------------------------------------- |
| zellij-entry | `dotfiles/immutable/terminal/.config/zellij/scripts/`         | immutable（须 `blue home`） | [zellij-entry.md](terminal/zellij-entry.md)       |

## 终端：tmux

tmux 自动接入链路已由 zellij 接管（fish 钩子改接 zellij），以下脚本不再被自动调用，仅作为手动工具与排障手段保留。tmux 会话里的 shell 不会被套 zellij（`$TMUX` 守卫），反向亦然。

| 脚本                                                                                                          | 源码                                                | 部署                        | 手册                                            |
| ------------------------------------------------------------------------------------------------------------- | --------------------------------------------------- | --------------------------- | ----------------------------------------------- |
| terminal-entry / session-hub / session-selector / attach-entry / status-by-terminal / window-jump / which-key | `dotfiles/immutable/terminal/.config/tmux/scripts/` | immutable（须 `blue home`） | [tmux-scripts.md](terminal/tmux-scripts.md)     |
| sidebar-toggle                                                                                                | 同上                                                | 同上                        | [sidebar-toggle.md](terminal/sidebar-toggle.md) |
| sidebar-render.scm + sidebar/*.scm                                                                            | 同上                                                | 同上                        | [tmux-sidebar.md](terminal/tmux-sidebar.md)     |

## 主题

| 脚本                                                                       | 源码                                                   | 部署                               | 手册                                         |
| -------------------------------------------------------------------------- | ------------------------------------------------------ | ---------------------------------- | -------------------------------------------- |
| `{dark,light}-mode.d/0-apply-theme.sh` + theme-common.sh + nosd-portal-run | `dotfiles/immutable/nosdshell/.local/{libexec,share}/` | immutable → mode.d / dbus services | [darkman-theme.md](desktop/darkman-theme.md) |
| set-theme.sh                                                               | `dotfiles/immutable/nosdshell/.config/darkman/script/` | immutable                          | [set-theme.md](desktop/set-theme.md)         |

## 桌面与系统零散脚本

niri 窗口切换与面板、非 NixOS GPU 链接、KeePassXC 凭据、ALSA 解静音兜底、只读家目录体检、Live ISO 的 fish 载荷合成一篇：[misc-scripts.md](desktop/misc-scripts.md)。全部在 `dotfiles/immutable/`，改源后须 `blue home`。

`winapps-watchdog` 位于 `dotfiles/immutable/utilities/.local/bin/`，由 `source/config.org` 的 Home Shepherd 服务启动，负责探测 WinApps guest 并在冻结时执行 NMI / `system_reset`；改源后须 `blue home`。

mutable 侧另有 `hotspot`（WiFi 热点启停，仅 2.4G（AP 与 STA 同信道），客户端流量走 mihomo TUN 代理；`blue stow tools/hotspot`，改源即生效）：[hotspot.md](desktop/hotspot.md)。

## emacs

Emacs 配置为 UniEmacs 子模块（`dotfiles/mutable/emacs/.config/emacs/`，mutable stow 包，保存即生效）；插件包由本仓库 `source/config.org` 的 `<<emacs-packages>>` 经 Guix home 提供。配置工作手册见子模块内的 `AGENTS.md`。

## 专题手册（不在本目录）

| 主题                                        | 手册                                                                   |
| ------------------------------------------- | ---------------------------------------------------------------------- |
| blue 不可用时的应急部署与纯手动命令序列     | [`docs/operations/emergency-blue.md`](../operations/emergency-blue.md) |
| Live ISO 自主打包                           | [`docs/operations/iso-build.md`](../operations/iso-build.md)           |
| Chroot 救援（tmpfs 根 + LUKS + Btrfs 子卷） | [`docs/operations/rescue-chroot.md`](../operations/rescue-chroot.md)   |
| 加密入仓配置管理                            | [`docs/systems/secrets.md`](../systems/secrets.md)                     |

## 子模块

`tools/linux-setup/` 为子模块，文档在其自身 `docs/`（保持子模块自包含）：索引见 [`tools/linux-setup/docs/README.md`](../../tools/linux-setup/docs/README.md)（justfile 全 recipe、六个 scripts/ 脚本、AI 容器专题）。其余子模块的文档同理，父仓库索引链接过去，不复制内容。

## config.org 内嵌脚本

内嵌脚本不进 `docs/`：按 CONVENTIONS §5 写在 `source/config.org` 代码块旁的 org 正文里。按 `#+NAME:` 块名检索（`blue block-show <块名>` 可单独提取）：

| 块名                                                | 内容                                                                            |
| --------------------------------------------------- | ------------------------------------------------------------------------------- |
| `maint-check` / `maint-dry-rebuild` / `maint-build` | 文件头的维护操作 Babel 块                                                       |
| `mihomo-run`                                        | 解密订阅、渲染模板并 exec mihomo                                                |
| `nm-dispatcher-trusted-connection`                  | NetworkManager dispatcher：可信 WiFi 接口进出 nftables 集合                     |
| `nftables-reconcile`                                | 重载后恢复动态 nftables 接口集合成员                                            |
| `winapps-watchdog`                                  | WinApps guest 健康探测、NMI 转储与 system_reset 恢复                            |
| `cpu-dma-latency` / `ac-cpu-dma-policy`             | 低延迟设备持有与外接电源状态策略                                                |
| `tuned-services`                                    | tuned 服务与 tuned-ppd 档位映射（profile 在 `source/files/tuned/`，无内嵌脚本） |
| `ppd-profile-switch-services`                       | 电源事件驱动 PPD 档位：udev 规则与开机初始化调 `powerprofilesctl set`           |
| `usb-power-services`                                | USB autosuspend udev 规则（600s 空闲挂起 + VID:PID 白名单）                     |
| `root-services`                                     | `beesd-run` 启动包装                                                            |
| `50-hibernate.rules`                                | polkit 休眠授权规则（JavaScript）                                               |
| `fish-cfg`                                          | fish 交互 shell 集成模板                                                        |
| `clipsync`                                          | X11 与 Wayland CLIPBOARD 双向同步守护（Guile）                                  |
| `logind-lock-bridge`                                | 接住 logind `Session.Lock` / `PrepareForSleep(true)` 信号转调 nosdshell 锁屏    |
| `timer-services`                                    | 接通外接电源时运行 Flatpak 用户更新                                             |
| `kb-backup-script`                                  | 每日提交 ~/Documents/Org 知识库                                                 |
