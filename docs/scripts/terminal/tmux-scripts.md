<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# tmux 入口脚本速查 — 终端接入、会话中枢、附着收敛与窗口跳转

`dotfiles/immutable/terminal/.config/tmux/scripts/` · immutable → `~/.config/tmux/scripts/`（改后须 `blue home`） · `tmux.conf` 键位绑定；`session-selector`、`terminal-entry`、`session-hub` 可手动调用

六个脚本分两条链，互不依赖：

- **接入链（自动，无需用户操作）**：宿主应用里起交互 fish → `terminal-entry` 判定终端身份并算出会话名 → `attach-entry` 收敛进该会话。任何默认起 `$SHELL` 的宿主（kitty / ghostty / wu / Qoder / VSCodium / zcode / Emacs ghostel）都被覆盖，关掉宿主窗口时 tmux server 与进程继续存活。
- **中枢链（手动，`prefix+S` 或 `hub`）**：`session-selector` 列出 tmux 会话与 herdr workspace → `session-hub` 按选择分发（tmux 内 `switch-client`，tmux 外 `attach-entry`，herdr 项则起 herdr）。

2026-11-13 起 kitty 启动不再自动弹选择器；`session-selector` 改由中枢调用，仍保留手动入口。侧栏不再是附着时的默认动作（见 §attach-entry）。

## terminal-entry

判定「当前这个终端是哪个宿主开的、该进哪个会话」，只做计算不做附着。输出单行会话名 `<kind>@<slug>`，由 `conf.d/99-terminal-entry.fish` 消费。

```bash
terminal-entry            # 会话名，如 wu@Guix-configs
terminal-entry --detect   # 只输出 kind，排障用
terminal-entry --slug     # 只输出当前目录的 slug
```

### 分隔符为什么是 `@`

tmux 的 session 名不允许 `:` 与 `.`（两者是 target 语法 `session:window.pane` 的分隔符），`@` 不参与 target 解析，可以安全用作 kind 与 slug 的分界。

### kind 判定顺序

1. **环境变量**（便宜且精确）：`TERM_PROGRAM=ghostty` → `ghostty`，`INSIDE_EMACS` → `emacs`，`KITTY_WINDOW_ID` → `kitty`，`WEZTERM_PANE` → `wezterm`。
2. **`/proc` 祖先链**兜底，最多 6 代：读 `/proc/<pid>/comm` 匹配 `qoder*` / `codium` / `zcode` / `wu` / `emacs*` / `kitty` / `ghostty` / `code` / `foot` / `alacritty` / `konsole` / `gnome-terminal*`。

VS Code 系终端（Qoder / VSCodium / zcode / wu）一律走第 2 条：它们都设 `TERM_PROGRAM=vscode`，无法互相区分；而 `terminal.integrated.inheritEnv=false` 会清掉大部分继承变量，环境变量本身也不可靠。进程名反而是稳定的。

**进程名一律按前缀匹配，实测值与直觉不同**：Guix 的 wu 包进程名是 `wu-editor` 而不是 `wu`，Electron 系还会派生出 `MainThread` 之类的线程名子进程。所以模式写成 `wu*` / `qoder*` / `codium*` / `zcode*`，精确匹配 `wu` 会漏掉真实进程。排查方法：`ps -eo pid,ppid,comm` 找出终端 shell 的父进程名，别猜。

未识别的宿主回落 `term` 并照常接入：统一环境与进程存活对陌生终端同样有价值。

### slug 规则

在 git 仓库内取仓库根目录名（`git rev-parse --show-toplevel`），否则取当前目录名，`$HOME` 特判为 `home`。因此同一项目的任意子目录都收敛到同一个会话。

只清洗 `:` `.` `@` `|` 四个字符（tmux target 分隔符、会话名分隔符、selector 输出协议符），其余字符包括中文原样保留。

同名不同项目的目录会落到同一个会话（多 window），这是刻意的取舍：slug 加父目录会让会话名不可读，而多 window 本身就是可用的隔离。

## session-selector

统一的 tmux / herdr / 普通 shell 会话选择器，用 fzf 列出候选、输出**一行到 stdout**。

### 输出契约

| stdout 输出                                       | 含义                                 |
| ------------------------------------------------- | ------------------------------------ |
| `tmux\|main`                                      | 进 tmux 主会话 `main`（不存在则建）  |
| `tmux\|new`                                       | 新建会话（消费方 prompt 输入语义名） |
| `tmux\|<name>`                                    | attach 命名会话                      |
| `herdr\|<workspace>` / `herdr\|new`               | herdr 同构（default workspace 用真名） |
| `shell`                                           | 留普通 shell                         |
| `__header__`                                      | 误选分组标题行 → 消费方重弹          |
| 空输出                                            | ESC / 取消 → 留普通 shell            |

**分隔符 `|` 本身就是协议符**，kind 段允许含 `|`，消费方用 `string split -m 1 '|'` 只切第一刀。改任何一项（字段名、分隔符、空值语义）必须同步改调用方（`session-hub`）。

target 一律是可直接传给 tmux / herdr 的真实名字，不设内部别名：`tmux|main` 就是会话 `main`，`herdr|Quake` 就是 workspace `Quake`。早期版本用 `default` 当 `main` 的别名，导致中枢拿到 key 后还要二次查表，已移除。

### 显示列与分组

行内第一列是协议 key，第二列起是显示文本（fzf `--with-nth=2..`）。tmux 段按会话名的 kind 前缀分组：

- `wu@Guix-configs` 归入 `wu` 组、`qoder@myproj` 归入 `qoder` 组，组头只打一次 kind，条目只显示 `@` 之后的 slug。
- 手工命名（不含 `@`）的会话统一归入 `manual` 组。
- `main` 单列在最前，不参与分组。

每条显示 `<slug>  <路径>  · <当前命令>  [运行中]`：路径把 `$HOME` 缩写为 `~`，命令取该会话当前活动 pane 的 `#{pane_current_command}`（多 pane 时按 `#{window_active}#{pane_active}` 挑唯一一个）。这两列是中枢「看一眼就知道这个会话在干什么」的依据，采集成本是每次刷新各一次 `list-sessions` 与 `list-panes`。

`main` 的状态标记有三种：`[运行中]`（有 client 附着）、`[占位中]`（会话存在但无人附着）、`[未创建]`（列表里仍可见，点它即建）。

### 全容错查询

tmux 与 herdr 段各自独立探测（`command -v` + 所有查询 `2>/dev/null || true`），后端缺席时只是少一段候选，**不报错退出**。菜单恒含 `shell` 项与 `__header__` 分组标题；标题输出哨兵而非空行，用于区分「误选」与「取消」。

两条提前退出分支：

- **无任何复用器**（`has_mux == 0`，tmux 与 herdr 都没装）：直接 `echo shell` 退出，不弹只有一项的菜单。
- **`fzf` 缺失**：stderr 打 `session-selector: fzf 未安装，无法弹出选择列表`，stdout 留空，按取消语义 `exit 0`。

fzf 空结果（ESC / 取消）同样静默 `exit 0`。非 tty 时 ANSI 颜色退化为空，便于管道测试。

### 名字含分隔符的会话

生产端过滤掉名字含 `|` 的会话（tmux 与 herdr 段各有一处）：`| ` 是输出分隔符，不加过滤会让协议错位，消费端拿到的 kind 就不是原名。

### fzf 参数

`--reverse --no-multi --delimiter=$'\t' --with-nth=2.. --ansi --header="选择会话环境" --height=~60% --bind 'start:pos(2)'`：行内第一列是协议 key、第二列起是显示文本，`--with-nth=2..` 只展示后者。

`start:pos(2)` 让初始光标落在第 2 项——第 1 项恒为 `Tmux 会话` 分组标题，不跳过去的话用户按 Enter 会选中标题而不是第一条会话（真机实测踩到过，表现是「菜单弹出、回车无效」）。

## attach-entry

tmux 会话统一入口，把「存在就 attach、不存在就建」收敛成固定三步（侧栏可选）：

```bash
attach-entry <session> [-n win] [-c dir] [--create] [--sidebar]
```

| 步  | 动作                                                               | 失败处理                  |
| --- | ------------------------------------------------------------------ | ------------------------- |
| 1   | `tmux has-session -t <ses>` 预检；缺失且 `--create` 时 detached 建 | 无 `--create` 则 `exit 1` |
| 2   | 仅 `--sidebar`：`set-option @sidebar_visible 1` + `sidebar-toggle follow` | `\|\| true` 静默    |
| 3   | `exec tmux attach-session -t <ses>`                                | 退出码透传                |

**侧栏默认关闭**（2026-11-13 改）：接入链会在每个宿主应用里自动附着，一个登录期能攒出几十个会话，逐会话铺 Guile 渲染侧栏既慢又吵。需要侧栏时用前缀 `B` 或显式 `--sidebar`。改动前的行为是恒开，调用方不必再传参数。

红线：

- **绝不串联 tmux 命令链**（`a ; b ; c` 有竞态闪退），步骤分开发送。
- **attach 那一步必须是 `exec`**：退出码透传是契约的一部分（`0` = 正常 detach，调用方结束；`≠0` = 调用方回选择界面），改成普通调用就丢了信号。
- 中间步骤失败**不阻断** attach，由 attach 的退出码决定回退。
- session 缺失且未给 `--create` 时**静默 `exit 1`**——没有任何报错文案，`2>/dev/null` 下的 `has-session` 失败不打印东西。
- 非法参数（缺 `-n`/`-c` 的值、给多个裸 session、给未知旗标）→ usage + `exit 2`。
- 预检用 `has-session` 而非直接 `new-session`：`new-session` 遇重复名的退出码不可靠。

## session-hub

会话中枢：把 `session-selector` 的选择结果分发到对应动作。刻意不做常驻面板，默认界面保持干净。

两个入口，同一份逻辑：

| 入口        | 触发                      |
| ----------- | ------------------------- |
| tmux 内     | 前缀 `S`（`display-popup`）|
| shell 内    | `hub`（`fish/functions/hub.fish`）|

按当前位置与所选 kind 分四种走向：

| 位置    | 所选 kind | 动作                                                        |
| ------- | --------- | ----------------------------------------------------------- |
| tmux 内 | `tmux`    | `switch-client -t <name>`（会话不存在则先 detached 建）      |
| tmux 内 | `herdr`   | 在新 tmux 窗口里起 `herdr --session <ws>`                    |
| tmux 外 | `tmux`    | `exec attach-entry <name> --create -c $HOME`                 |
| tmux 外 | `herdr`   | `exec herdr --session <ws>`                                  |

位置靠 `$TMUX` 判定，不额外传参：`display-popup` 里的进程继承 `TMUX`，shell 里调用则没有。

`__header__` 是分组标题哨兵，fzf 允许选中它。中枢按 selector 的契约处理：选中标题就重弹，连按三次仍是标题则放弃，绝不把标题当会话名传下去（真机实测踩到过，表现同样是「回车没反应」）。

`herdr|default` 视为「用 herdr 自己的默认 workspace」，转成不带 `--session` 的调用；其余 workspace 名直接透传。选择 `shell` 或取消（空输出）时静默 `exit 0`，调用方继续留在原地。

新建会话项会 `read` 一个名字，空输入回落 `term@<当前目录名>`，与自动接入的 slug 规则一致。

窗口名用 `herdr-<ws>` 而不是 `herdr:<ws>`：`:` 在 tmux target 里是 session/window 分隔符，出现在窗口名里会让后续 `-t` 寻址歧义。

## window-jump

跨 session 模糊跳转窗口：`tmux list-windows -a` 收集全部会话的窗口 → fzf 选择 → 同 session 走 `select-window`，异 session 走 `switch-client -t <session>:<index>`。

调用方是 `tmux.conf` 的 `bind f display-popup -E -w 80% -h 60% -b rounded`——**必须经 `display-popup` 运行**，它需要交互 TTY，独立调用会阻塞在 fzf 上等输入。

列表行格式（tab 分隔）：

```
#{session_name}  #{window_index}  #{window_name}  #{pane_current_path}  #{window_panes}
```

显示侧把路径压成 basename、`window_panes` 渲染成 `pane`/`panes`，当前 session 的窗口前缀 `[当前]`，异 session 的后缀 `← <session>`；`--with-nth=1` 只展示第一列，解析时再按 tab 切出 session 与 index。

无可跳转窗口时 `tmux display-message "没有可跳转的窗口"` + `exit 0`；ESC 取消同样静默 `exit 0`。

## which-key

快捷键速查 popup。无参数、无状态、无副作用，实体是一串 `printf` 拼出的静态文案，末尾 `read -n 1` 等按键。调用方是 `tmux.conf` 的 `bind \? run-shell "bash ~/.config/tmux/scripts/which-key"`。

单条命令：

```bash
tmux display-popup -E -w 70% -h 64% -b rounded "printf … && read -n 1"
```

`-E` 使 popup 内命令结束后自动关闭。**文案与 `tmux.conf` 的实际绑定是手工同步关系，没有自动对账**——改键位必须同时改这份速查表。
