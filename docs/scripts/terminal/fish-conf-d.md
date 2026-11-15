<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# fish conf.d — 启动初始化碎片

`dotfiles/immutable/terminal/.config/fish/conf.d/*.fish` · immutable → `~/.config/fish/conf.d/`（改后须 `blue home`） · fish 每次启动按字母序加载全部碎片

**数字前缀是唯一的排序契约**——fish 本身只按文件名字母序加载，前缀是人为约定的执行顺序，改名即改序。

| 文件                        | 作用                                                                 |
| --------------------------- | -------------------------------------------------------------------- |
| `00-load-functions.fish`    | 提前 source `functions/*.fish`（**必须存在**，见下）                 |
| `01-guix.fish`              | 登录 shell 经 `fenv` 继承 `~/.profile`（guix profile 环境）          |
| `05-gpg.fish`               | 交互 shell 导出 `GPG_TTY=$(tty)`，供 git 调 gpg 与 pinentry 定位终端 |
| `05-java.fish`              | JDK 切换器 `__set_jdk` 与启动回放，细节见 fish-functions.md          |
| `05-path.fish`              | Nix profile + `PNPM_HOME` + `~/.local/bin` 路径注册                  |
| `10-github-token.fish`      | `type -q gh` 守卫后动态导出 `GITHUB_TOKEN` / `GH_TOKEN`              |
| `10-settings.fish`          | alias / abbr 集中登记（纯表，无逻辑）                                |
| `20-greeting.fish`          | 首个 prompt 前跑 fastfetch + lolcat 格言                             |
| `99-command-not-found.fish` | `fish_command_not_found` → `guix locate` → `guix shell`              |

## 00-load-functions.fish

**这个文件必须存在。** fish 对 `functions/` 是惰性 autoload，但 `conf.d/` 之间会**互调函数内部实现**（典型如 `05-java.fish` 的启动回放直接调 `__set_jdk`）——等 autoload 会错过初始化时机。

`XDG_CONFIG_HOME` 缺省回退 `$HOME/.config`；逐文件 `source`（字母序 glob），目录不存在时静默跳过。

## 01-guix.fish

`status --is-login` + `not set -q __fish_login_config_sourced` 是**双守卫**，保证 `~/.profile` 只被 source 一次。source 完立刻 `set -e fish_function_path[1]`——fenv 会把自己的路径插到 `fish_function_path` 首位，不删会盖掉本包的 `functions/`。

## 20-greeting.fish

`--on-event fish_prompt` 注册后在函数体第一行**自我 `functions -e`**，故整个欢迎输出只在首个 prompt 跑一次。

`set -q GUIX_ENVIRONMENT; or set -q CONTAINER_ID; and return` 是刻意的 `or` / `and` 链：guix shell 内（`GUIX_ENVIRONMENT`）或 distrobox 内（`CONTAINER_ID`）任一成立即跳过欢迎输出。

## 10-github-token.fish

单一事实源是 gh 凭据，`gh auth token` 动态读取、不落盘；`type -q gh` 守卫后导出 `GITHUB_TOKEN` / `GH_TOKEN`。token 轮换入口统一为 `gh auth login`，本文件无需改动；github.com 的 git 推拉同样走 gh（见 misc-scripts.md §凭据）。已知副作用：环境里有 `GH_TOKEN` 时 `gh auth status` 会额外显示一条 `Active account: false` 的同名账号条目，属 gh 对环境变量凭据的正常呈现，非登录态损坏。

**守卫不可省**：gh 缺失时 `command gh` 走 fish 的 command-not-found 路径，其诊断输出走 shell 自身 stderr、**绕过硬重定向 `2>/dev/null`**（实测 fish 4.7），没装 gh 的机器每次启动都刷一条错。`type -q gh` 让查找根本不发生，是唯一有效的静默手段。

## 99-command-not-found.fish

`fish_command_not_found`：`guix locate <cmd>` 取首个含 `/bin/` 的包 → 执行 `guix shell <pkg> -- <cmd>…`。找不到包时回落 fish 自带的 `__fish_default_command_not_found_handler`。

**`$history[1]` 是关键 hack，也是已知限制**：fish 的 not-found handler 拿不到用户输入的原始参数，只能从 `$history[1]` 取回整条命令行再按空格重拆——**复杂引号参数会被二次拆分**。参数需要原样保留时用脚本里的另一个函数 `try <cmd> [args...]`，它是显式入口，`$argv` 完整透传，无此限制；找不到包时返回 `127`。

**`command <name>` 前缀是 not-found 路径的铁律**：handler 与 `try` 的 `guix locate` 管道只认 `command grep` 这类外部命令直调，**严禁裸写会 alias 化的命令名**。`10-settings.fish` 的 `alias grep rg` / `alias cat bat` / `alias ls eza` 在 fish 4.7 是**运行时展开**（函数先定义、alias 后登记，调用时照样替换）——handler 自己就活在 command-not-found 事件里：裸 `grep` 被换成 `rg`，rg 缺失又触发 handler 找 `rg`，形成无限递归，栈耗尽前刷出数十层 backtrace（实测 64 轮 / 740+ 行）。`05-java.fish` 的 `__set_jdk` 管道与回放同理：登录态加载时 alias 尚未登记（`05-` 先于 `10-settings`）不会触发，但交互态 `jdk set <ver>` 时 alias 已生效，裸 `grep` / `cat` 一样递归，故同加 `command` 前缀。同类暴露但不在登录路径、暂未处理：`functions/denv.fish` 的 `cat`/`find`/`ls` 与 `functions/java_tools.fish:21` 的 `cat`，按需调用不刷登录屏，触及时同法加 `command` 前缀。

## 99-selector.fish（已移除）

2026-11-13 起 kitty 使用原生左侧标签栏替代 tmux 侧栏，启动不再自动弹出 tmux / herdr / shell 选择器；`fish/conf.d/99-selector.fish` 已删除。`~/.config/tmux/scripts/session-selector` 改由会话中枢（`prefix+S` / `hub`）调用，输出契约见 [tmux-scripts.md](tmux-scripts.md) §session-selector。

## 99-terminal-entry.fish

把任何宿主应用里起的交互 fish 接入统一 tmux server：调 `terminal-entry` 求当前终端应有的会话名，再交给 `attach-entry --create` 附着。宿主窗口关掉时 tmux server 与进程继续存活，环境由 server 统一供给而不是逐宿主继承。

会话名只表达「宿主 + 目录」，同一目录再开一个终端时 `attach-entry` 会分流到空闲的序号会话（`<name>-2`…），否则两个终端会镜像同一个 window（tmux 的 current window 是会话级共享）。关掉的终端不会被复用进别人的会话，重开时接回原会话。详见 [tmux-scripts.md](tmux-scripts.md) §attach-entry。

**必须挂在 `fish_prompt` 事件上，不能在 conf.d 顶层直接执行**。实测 fish 4.7.1 的加载顺序是 conf.d → config.fish（vendor 的 `share/config.fish` 在末尾 source conf.d，用户 `~/.config/fish/config.fish` 更晚），顶层 exec 会把 config.fish 里的 `fish_add_path` 一起吞掉。`fish_prompt` 在配置全部就绪、首个提示符渲染前触发，既保顺序又只在交互会话发生。函数体第一行 `functions -e` 自我删除，保证一次会话只跑一次。

守卫链（任一成立即跳过）：`$TMUX` 已设（防嵌套）、`TERMINAL_ENTRY_DISABLE`（逃生门）、`$HERDR_ENV`（herdr 自带 workspace/pane 会话管理，pane 里的 shell 不再叠一层 tmux）、`$SSH_CONNECTION` / `$SSH_TTY`（远程会话默认不接管）、`$CONTAINER_ID`（distrobox / toolbox 内）。设 `TERMINAL_ENTRY_FORCE` 可越过后三条。

**不用 `exec` 调 attach-entry**：正常 detach 后回到本 shell 而不是掉回桌面。

`terminal-entry` 返回空（脚本缺失或失败）时按「不接入」处理，宁可留普通 shell 也不吞掉终端。
