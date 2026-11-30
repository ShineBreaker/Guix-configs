<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# zellij-entry — 交互终端接入 zellij 的确定性入口

`dotfiles/immutable/terminal/.config/zellij/scripts/zellij-entry`（Guile）· immutable → `~/.config/zellij/scripts/`（改后须 `blue home`） · 消费方 `fish/conf.d/99-terminal-entry.fish`

## 架构定位

zellij 在本仓库是**持久化容器**，不是窗口管理器：一个 shell 一个 session，session 的唯一职责是让 shell 在宿主终端关闭后继续存活。分屏由外层（niri / kitty / IDE 面板）承担，工作区导航暂不重建。

与旧 tmux 链路的关键差异：

| 维度       | 旧 tmux 链路                                    | zellij 链路                                          |
| ---------- | ----------------------------------------------- | ---------------------------------------------------- |
| 会话身份   | `kind@slug`（宿主 + 目录，依赖 /proc 祖先链）   | 纯 `slug`（目录），无宿主探测                        |
| 共享模型   | 同名共享 + 镜像冲突 + `-N` 分流                 | 一 shell 一 session，永不共享；`-N` 是独立新现场     |
| 环境供给   | server 全局环境冻结 + update-environment 遮蔽战 | POSIX 原生继承（每 session 一个 server 进程）        |
| attach     | has-session 预检 + 三步纪律（竞态窗口）         | `zellij attach -c` 原子语义                          |
| 占用检测   | tmux list-clients                               | sqlite 索引 + `ss` 数 ESTAB 连接                     |
| 孤儿恢复   | 无（会话附着与否不改变接入行为）                | 有：孤儿 session 自动恢复（「窗口不死」的核心兑现） |

## 状态机

```
candidates = 索引中所有 slug 系 session（slug, slug-2, slug-3, …）
1. 存在孤儿（存活 socket 且 ESTAB=0）→ resume 序号最小者（zellij attach）
2. 否则取最小空闲序号（不存在或已死）→ zellij attach -c 原子创建
3. 任何一步失败 → 退出码非零 → fish 钩子按「不接入」处理，留普通 shell
```

每一步都是纯查询，无锁、无 hook、无启发式。两个终端同时启动的竞态由 zellij 自己的 `attach -c` 原子性兜底：输的一方拿到的是「会话已存在」的 attach，不会出现第三个状态。

## 占用检测原理

zellij 0.46 起把 session 元数据写进 `~/.cache/zellij/contract_version_1/session_index.sqlite`（`sessions` 表：`name` / `id` / `folder` / `created_at` / `last_used_at`）。`id` 是 12 位随机 hex（48bit UUIDv4 截断），同时是 socket 文件名：

```
socket 路径 = $XDG_RUNTIME_DIR/zellij/contract_version_1/<id>
```

**socket 文件名与 session 名没有哈希关系**（md5/sha 全家都试过），必须经 sqlite 反查。

占用数法：`ss -xaH` 输出中，`state=ESTAB` 且 local address 恰为 socket 路径的行数。实测每个 client 连接恰好产生一行 ESTAB（listener 行 state=LISTEN 被排除），1→2→1 精确跟随 client 增减。

server 死活判定：socket 文件存在即活着（server 退出时 socket 被 unlink）。索引中的行在 session 死后不删除（供 resurrection），所以「在索引里」不等于「活着」。

## 用法

```bash
zellij-entry [DIR]        # 计算目标会话并接入（fish 钩子消费）
zellij-entry --slug DIR   # 只输出 slug（排障）
zellij-entry --plan DIR   # 只输出决策 resume:<name>|create:<name>（排障）
```

## slug 规则

与旧链路一致：git 仓库内取仓库根目录名，`$HOME` 特判 `home`，否则取当前目录名；清洗 `: . @ |` 与空白为 `_`，其余字符（含中文）原样保留。

## fish 钩子的守卫

`conf.d/99-terminal-entry.fish` 按序短路：

1. `$ZELLIJ` 已设 → 在 zellij 内，防嵌套
2. `$TMUX` 已设 → tmux 兼容期守卫：tmux 里的 shell 不再套 zellij
3. `$TERMINAL_ENTRY_DISABLE` → 逃生门
4. `$HERDR_ENV` → herdr 自带会话管理
5. `$SSH_CONNECTION` / `$SSH_TTY` / `$CONTAINER_ID` → 远程与容器默认不接管（`TERMINAL_ENTRY_FORCE` 可强制）
6. `zellij` 不在 PATH → 不接入

## zellij 配置要点（`~/.config/zellij/config.kdl`）

| 键                                | 值                | 原因                                                                                     |
| --------------------------------- | ----------------- | ---------------------------------------------------------------------------------------- |
| `default_mode`                    | `"locked"`        | 按键直通 shell，zellij 不抢键。**值必须带引号**，裸 `locked` 是 KDL 解析错误 |
| `keybinds preset`                 | `"unlock-first"`  | Ctrl+g 解锁后按一次模式键做事，做完自动锁回，不需要手动再锁；F12 overlay 绑定底栏显隐 |
| `hidden_bars_notification`        | `false`           | hide-bars 不再每次弹「Bars hidden」通知（接入层会频繁触发） |
| `pane_frames`                     | `false`           | 容器无边框                                                                               |
| `default_layout`                  | `"compact"`       | 最小提示行，接近纯终端                                                                   |
| `show_setup_screen`               | `false`           | 安装向导会抢占首个会话输入焦点（`show_startup_tips` 管不住它）                           |
| `support_kitty_keyboard_protocol` | `true`            | 内层程序可启用 kitty 协议第 1 级（消歧义）                                               |
| `copy_command`                    | `"wl-copy"`       | 复制直写 wayland 剪贴板                                                                  |
| `session_serialization`           | `true`            | 占用检测依赖 session_index.sqlite                                                        |

## 底栏显隐体系

三层互补，覆盖「平时不占视线、按前缀才出现、需要详情能唤出」：

1. **默认隐藏**：`zellij-entry` 在 create 路径对新 session 执行 `zellij action hide-bars`（同步一次 + fork 双重脱离 watcher 轮询 4 秒兜底 server 就绪竞态）。隐藏状态属于 session 生命周期，F12 打开后再 detach/attach 不会丢失——所以 resume 路径不重复隐藏，尊重用户现场。
2. **按前缀浮现**：zellij 原生 mode-hints——bars 隐藏状态下切到任何非 locked 模式时，底部浮出小号提示层显示当前模式的按键（如 `NORMAL` 层列出 `p Pane / t Tab / r Resize…`）。这正是「按下前缀键才显示」的官方实现，无需任何编排。锁回 locked 即消失。
3. **F12 显式开关**：locked 模式内直接 `ToggleBars`（不经过 modal 切换），唤出完整底栏查看详细键位与 session 状态，再按收回。F12 在 fish 与常见 CLI 中无人占用。

**底栏的 `LOCKED` / `NORMAL` / `PANE` 字样**是当前输入模式指示：`LOCKED` 表示按键直通 shell（zellij 不响应任何键）；按 Ctrl+g 解锁后进入 `NORMAL`，此时按一次模式键（`p`/`t`/`o`…）进入对应模式做事并自动锁回。这不是「锁定不能操作」，而是容器形态的默认安全态。

## 排障要点

- **`zellij action dump-screen` 只导出 pane 内容，不含 UI 层**（底栏/mode-hints/通知都在 UI 层）。验证 UI 行为必须用终端模拟器（pyte）渲染原始输出流，正则 strip ANSI 会丢 popup 层内容。
- **mode-hints 只在 bars 隐藏时浮现**（`mode_hints_wanted` 要求 `hidden_bars` 非空）。bars 可见时 Ctrl+g 的模式变化体现在底栏文字上。
- **watcher 的双重 fork**：第一重子进程立即退出，孙进程脱离 fish 的被等待关系，避免 fish 进程表残留僵尸；输出全进 /dev/null。
- **`ToggleBars` 语义**：任何 bar 隐藏时先全显，全显时按名隐藏。F12 在其上叠加一层「开/关」直觉即可，不要试图把显隐编排进 Ctrl+g——unlock-first 的自动锁回路径太多，会产生状态歪斜。

## 已知边界

- **内存**：每 session 一个 server 进程，RSS 40-60MB（wasm 插件运行时）。日常 10 个终端 ≈ 500MB。
- **按键**：zellij 只支持 kitty 协议第 1 级增强；Shift+Enter 降格为 `\n`、Ctrl+Shift+字母丢失。pi 上游已适配（commit 51d5326），但 pi 1.7.0 之前的版本不含该修复。
- **resurrection 不可依赖**：shell 退出后 session 消失，索引中的死记录不参与接入决策。「窗口还在跑」的现场才是持久化对象。
- **镜像仍可手动达成**：`zellij attach <已占用会话>` 不踢人而是镜像共享——这是显式手动共享的通道，自动路径永远不会走到它。
- **tmux 里的 fish 不会被套 zellij**（`$TMUX` 守卫），反向亦然（`$ZELLIJ` 守卫）。两套复用器可以并存互查。
