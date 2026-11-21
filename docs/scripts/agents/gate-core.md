<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# gate-core.sh 与 anchors-lib.sh — agent 工具调用的判定核与规则源

`dotfiles/immutable/agents/.agents/{gate-core.sh,anchors-lib.sh}` · immutable → `~/.agents/`（改后须 `blue home`）· 调用方：zcode `~/.zcode/hooks/{bash,edit}-gate.sh`、DSH `dotfiles/mutable/agents/dsh/.local/share/dsh/profiles/agent-extensions/gate.js`（`anchors-lib.sh` 另被 zcode `session-start.sh` 直接 source）

判定核是三端共享的唯一真相源：CLI、行协议、环境变量与安全不变量全部定义在 `gate-core.sh`，适配器只做协议转换。`anchors-lib.sh` 只做「读 + 合并」，不含任何判定语义。**改匹配逻辑前先通读 §设计决策与不变量**——每条不变量在实现处都有一行注释指回该节。

**判定目标只有两条**：(1) 拦杀伤力大、不可逆的操作；(2) 拦会破坏声明式可复现性的操作（绕过 Guix 往系统装包、改系统状态）。日常开发反复使用且破坏面可恢复的命令不设闸——rm 只在危险目标上拦，patch/git apply 一类不拦，项目内 uv/venv 不拦，容器前缀命令整条放行。具体规则集（冻结清单、参数级正则、豁免条件）在 `anchors.json`，判定逻辑只在这里。

## 用法

```bash
gate-core.sh bash <cmd>    # Bash 命令判定；全部参数以 "$*" 合并成一条命令
gate-core.sh edit <file>   # 写入判定；只取首参为路径，待检内容从 stdin 读（可为空）
```

| 场景                     | 退出码 | 输出                       |
| ------------------------ | ------ | -------------------------- |
| 判定跑完（无论是否拦截） | 0      | stdout 行协议              |
| 无子命令或未知子命令     | 64     | usage 到 stderr，无 stdout |

**判定退出码恒 0**：拦截与否只体现在 stdout 的行类型里，不体现在退出码上（进程级失败属异常，由各适配器自己的 fail-closed 策略兜底）。

stdout 行协议每行一条 `TYPE<TAB>payload`，payload 内的换行由 `emit` 压成空格，保证一行一裁决。核实际发出的类型只有以下七种：

| TYPE         | 语义                                                  | 发出位置                        |
| ------------ | ----------------------------------------------------- | ------------------------------- |
| `BLOCK`      | 硬拦截，payload 为理由                                | frozen 命令 / git / 路径 / glob |
| `SENSITIVE`  | 待检内容命中 `sensitive_patterns`，payload 汇总 label | edit 敏感检测                   |
| `AUTO_ALLOW` | 只读白名单命中，无 payload                            | bash 白名单阶段                 |
| `REWRITTEN`  | 改写后的命令全文，payload 是新命令                    | bash 改写阶段                   |
| `NOTES`      | 命令替代偏好提示                                      | bash 改写阶段                   |
| `REDIRECT`   | 重定向建议                                            | bash 改写阶段                   |
| `HINT`       | 路径联动提示，可多条                                  | edit `path_hints`               |

核**不发** `RM_HINT`：`rm` 的提示语是 `BLOCK` 的 payload（命中词恰为 `rm` 时走专用文案）。`RM_HINT` 只出现在各适配器解析行协议的兼容分支里，是历史协议残留。

| 环境变量              | 语义                                                                                                              |
| --------------------- | ----------------------------------------------------------------------------------------------------------------- |
| `GATE_CWD`            | anchors 层级定位起点与 edit 的项目根判定基准，默认 `$PWD`；由适配器从宿主传入的 cwd 设置                          |
| `GATE_NO_WRITE_TOOLS` | `1` = 无写工具会话（DSH `gate.js` 按当前 agent 作用域检测后置位），只收窄输出，永不制造放行，见 §设计决策与不变量 |

依赖 `bash`、`jq`、`awk`、`sed`、`grep`、`realpath`（无 `realpath` 时两种路径模式都退化为 `readlink -f`）。刻意用 `set -uo pipefail` 而不带 `-e`：单个检查工具异常（如 `jq` 输出非预期）不应中断后续检查。

**人工总开关**：`/run/agent-gate.off` 存在即 `bash` 与 `edit` 全部**零输出**静默放行。`/run` 是 root 拥有的 tmpfs，创建与删除都要提权，而提权命令对 agent 恒冻，agent 自己打不开这个开关；重启自动清空，天然临时。开关只认固定路径，不接受环境变量改道；操作方式与约定见 `dotfiles/immutable/agents/AGENTS.md`。

## 判定流水线

两个入口共用同一阶段约定：命中并 emit → `return 0` 终止主流程；未命中 → `return 1` 继续下一阶段。顺序与早退语义不可变。

`bash` 链（`gate_bash`）：

| #   | 阶段                         | 命中即                                                                           |
| --- | ---------------------------- | -------------------------------------------------------------------------------- |
| 0   | 人工总开关                   | 存在即零输出返回                                                                 |
| 0b  | 容器前缀旁路                 | 首词是 podman/docker/distrobox 等时整条放行                                      |
| 1a  | `check_frozen_commands`      | 命令名冻结 + `frozen_command_args` 参数级 + `guix system` 双条件，命中发 `BLOCK` |
| 1a2 | `check_self_kill`            | pkill/killall/kill 会命中承载 shell 时发 `BLOCK`                                  |
| 1b  | `check_dynamic_shell_source` | 网络内容直接交给 shell/解释器执行发 `BLOCK`                                      |
| 1c  | `check_interactive_commands` | 交互式命令 / 裸 REPL 发 `BLOCK`                                                  |
| 1d  | `check_git_rules`            | `add -p`、`rebase -i` 发 `BLOCK`（commit 无限制，见下）                          |
| 1e  | `check_block_device_write`   | 重定向写裸设备发 `BLOCK`                                                         |
| 2   | `check_readonly_whitelist`   | 白名单命中发 `AUTO_ALLOW`                                                        |
| 3   | `check_protected_rule_files` | 非只读命令触碰 gate 规则源发 `BLOCK`                                             |
| 4   | `apply_rewrites_and_hints`   | 发 `REWRITTEN` / `NOTES` / `REDIRECT`，无拦截语义                                |

`git commit` 不再要求 `-m`：2026-10 前的硬拦「无 `-m` 的 commit 发 BLOCK」误伤了 `git commit -F <file>` 这类合法消息文件用法，已按用户决定整条移除；裸 commit 拉起交互式编辑器的挂起风险交由会话层自行承担。`add -p` / `rebase -i` 的拦截不变。

`edit` 链（`gate_edit`）：

| #   | 阶段                        | 命中即                                                                     |
| --- | --------------------------- | -------------------------------------------------------------------------- |
| 0   | 人工总开关                  | 存在即零输出返回                                                           |
| 1   | `check_meta_frozen`         | 全局 `anchors.json` 或 `_meta_frozen` 项目规则源发 `BLOCK`                 |
| 2   | `check_frozen_paths`        | 逻辑/物理任一路径命中冻结条目发 `BLOCK`                                    |
| 3   | `check_frozen_globs`        | 目标在项目内且命中 glob 发 `BLOCK`                                         |
| 4   | `check_deployed_locations`  | 直改 `~/.config/`、`~/.local/`、`~/.agents/` 下的 store 部署副本发 `BLOCK` |
| 5   | `check_sensitive_and_hints` | stdin 命中敏感模式发 `SENSITIVE`；`path_hints` 发 `HINT`                   |

`edit` 的项目根基准由 `GATE_CWD` 经 `find_git_root` 求得（`anchors-lib.sh` 提供），据此算出两个布尔量：逻辑路径落在 `PROJ` 内为 `INSIDE`（物理路径则为 `INSP`），后续多项检查按它们启停。`find_git_root` 只认 `.git` **目录**，找不到时返回入参本身——于是非仓库 cwd 下 `PROJ` 就是 cwd 自己，其下的一切都算「项目内」，`frozen_globs` 与 `path_hints` 照常生效，但要求 `INSIDE=0` 的 `~/.config` 直改保护不会触发。`check_deployed_locations` 只拦物理解析后落在 `/gnu/store/*-home` 的部署副本；尚未部署或不归 dotfiles 管理的普通文件（如工具新建的 `~/.local/share/<tool>/` 配置）放行。

## 设计决策与不变量

以下每条不变量在实现处都有一行注释指回本节，是历史绕过教训的清单——改动前先读。

**1. 冻结命令按命令位置的词序列匹配，引号感知。** `_cmd_segments` 逐字符扫描，只在引号外的命令边界（`;` `&` `|` `(` `)` 反引号、换行；`--` 不再切分）切片；引号内的分隔符与内容原样保留，引号状态跨行延续（多行 `sh -c '…'` 是一条命令）。匹配时主模式看**去引号片段**（引号内容抹成空格），再执行通道的段内子串仍看完整片段：`git config filter.lfs.clean "git-lfs clean -- %f"`、`grep 'a|sudo|b'`、commit message 里的冻结词都不再命中，而 `sh -c 'sudo x'` 照样拦。2026-11-10 翻转了旧取舍：剥引号全量匹配「宁可误拦」在 165 次实测拦截里产生 97% 误报，引号感知后降到 4%。

**2. 两项归一化堵完整路径与 env 前缀绕过。** 片段首词取 basename 后再判，`/run/current-system/profile/bin/sudo` 与 `~/bin/sudo` 同判；`FOO=/x sudo …` 的 env 赋值前缀循环剥离后再判首词。

**3. 再执行通道的段内子串兜底。** 片段首词属于 `sh`/`bash`/`dash`/`ash`/`env`/`nohup`/`xargs`/`ssh`/`parallel`/`find`/`exec` 时，除首词锚定外再跑一遍词边界子串匹配，堵引号包裹的间接执行：`sh -c 'sudo x'`、`xargs sudo`、`find . -exec sudo {} \;` 均命中。

**4. heredoc 正文只对 shell 解释器保留。** 消费者是 `sh`/`bash`/`zsh`/`dash`/`ash`/`fish` 时正文会被执行，保留进片段流参与匹配；python/node/deno/guile/perl/ruby 等解释器与数据消费者的正文都是数据，整体剔除——python 代码里的 `man = v.get(...)`、`r"Traceback \(most recent call last\)"` 不再被当成交互式命令。`cat <<E | bash` 视为交 shell 执行，正文保留。

**5. `guix system` 用「段首词 + 段内正则」双条件。** 同一片段必须首词为 `guix` 且段内含 `system (reconfigure|init)`；命令里分别出现 `guix` 与 `system reconfigure` 但不在同段（`echo guix system reconfigure`、`grep 'guix system reconfigure'`）不再命中。`--` 不再作为切分边界，`guix time-machine --channels=x -- system reconfigure` 整段首词是 `guix`，仍被拦。

**6. 明确放弃的极端 case，不要「修复」。** `$(printf %s su)do` 这类运行时才存在的命令替换拼接，以及解释器代码内部的动态拼接（`os.system("sudo …")`），追进去就等于全文子串匹配、误报无界，属对抗性构造而非 agent 自然行为。大小写 `SUDO` 不命中（冻结词按 anchors 原文匹配）。冻结词不在命令位置时不拦，如 `watch sudo x`。`zsh`/`fish` 不在再执行通道名单内，`zsh -c 'sudo x'` 不拦——扩充名单须先评估通道误报面。

**7. 预演与无破坏形态豁免是片段级的。** 只剔除纯看不动的形态：「首词是 `blue` 且片段含 `--dry-run`」「首词是 `just` 且片段含非空 `dry=`」「`git clean` 带 `-n`/`--dry-run`」「`git restore` 只动索引（`--staged`/`-S`，且不同时带 `--worktree`/`-W`）」，其余片段照常检查：`blue --dry-run rebuild; sudo x` 的 sudo 片段不被连带豁免；`sudo … --dry-run` 不豁免（首词不是 blue/just）；`just dry= rebuild`（空值）不豁免；`git restore --staged --worktree .` 仍拦（同时改了工作区）。

**8. 白名单在全部硬拦截之后，且只对单条命令生效。** `check_readonly_whitelist` 位于链尾，不构成绕过；命令文本含 `;`、`&`、`|`、反引号、`$(` 或**真正的输出重定向**（正则 `(^|[^0-9&])>`）时整个白名单跳过，`echo x > /etc/hosts` 因此不再拿到 `AUTO_ALLOW`（`2>`、`&>` 这类 fd 重定向不算）。白名单按首词 basename 匹配，`git` 仅在命令里不含写操作子命令时放行，`guix` 仅放行 `describe`/`show`/`search`/`hash`/`lint`/`size`/`graph`/`weather`。`env` 只在后续词全为 `NAME=VALUE` 赋值或选项时放行——`env rm -rf /` 是执行包装器，不是只读查看。

**9. 词法类检查也按片段流的首词判定。** 交互式命令、裸 REPL、git 规则都吃同一份片段流，不再对整条命令跑 ERE——`grep -iE 'ai-tone|less-ai'` 里的 `less`、`man = …` 里的 `man` 都不再误拦。`interactive_commands` 默认清空，只留 `bare_repl_commands`（裸 REPL 会真挂起）；实测 `man`/`less`/`more`/`vi` 在非 tty 下自动降级退出，不构成挂起风险。`git add -p` 限定命令位置，且管道喂答案（`printf … | git add -p`）视为非交互放行。

**10. 人工总开关只认固定路径。** `/run/agent-gate.off` 存在即静默放行且不输出任何内容——暂停态对 agent 不可见，与护栏不存在时表现一致。agent 可写的位置放同名文件一律无效，该文件只能人工 sudo 创建或删除。各适配器同样硬编此路径。

**11. `GATE_NO_WRITE_TOOLS=1` 只做输出降级。** 无写工具会话（DSH 的 simple-mode 一类 preset 只有持久 bash）里，`redirect_conventions` 的替代理由会引导模型去调不存在的 Edit 工具而死锁，故降级输出：`BLOCK` 不附 redirect ALT 而回落通用冻结理由、交互式命令去掉「请使用对应工具」尾巴、`NOTES` 与 `REDIRECT` 整条抑制；硬拦截、`AUTO_ALLOW`、`REWRITTEN` 一概不变。降级只收窄输出，不制造任何放行面。其他端不设该变量，行为零变化。

**12. edit 走逻辑与物理双路径，任一命中即拦。** `resolve_path` 的逻辑模式（`realpath -ms`，不解析 symlink）用于 meta-frozen 与部署位置检查——`~/.config` 下大量路径是 store 软链，物理解析会让这两类保护落空；物理模式（`realpath -mP`，解析 symlink）用于 `frozen_paths` 与 `frozen_globs`，防经 `/tmp` 等中转软链写入冻结目标。无 `realpath` 的系统上两种模式都退化为 `readlink -f`，双路径退化为同一路径。

**13. `frozen_paths` 的相对条目是前缀与后缀混合判定。** `~/` 开头的条目按逻辑与物理路径的前缀树匹配（尾斜杠先剥掉，否则双斜杠模式永不命中）；其余条目同时做四种判定：逻辑相对路径前缀、物理相对路径前缀、逻辑全路径子串、物理全路径子串。后两种子串判定不受 `INSIDE`/`INSP` 约束，因此像 `channel.lock` 这类短条目在任何位置都会被命中。

**14. `unless_inside` 是逐条目的条件豁免。** `frozen_paths` 条目支持 `{"path": ..., "unless_inside": "<dir>"}`，`_meta_frozen` 支持 `{"unless_inside": "<dir>"}`：`GATE_CWD` 物理解析后位于该目录内时该条目不拦（决策核仓库内的会话可维护自己的规则源）。逐条目判定意味着近层补一条无条件条目即可恢复拦截，且不违反「只加不减」；豁免只能由人工维护的规则源声明，cwd 之外的会话仍被同一条目拦住。`cwd_under` 对 base 与 cwd 都做物理解析，防 cwd 经软链指向目标目录误判。

**15. `_meta_frozen` 三态。** 只在目标 basename 为 `anchors.json` 时判：逻辑路径等于 `~/.agents/anchors.json` 的逻辑解即全局规则源，直接拦；文件存在且 `_meta_frozen == true` 即人工锁定的项目规则源，拦；`_meta_frozen` 是对象且声明了 `unless_inside` 而 cwd 不在范围内时拦。对象形式未声明 `unless_inside` 时不拦。

**16. 容器前缀整条放行。** 命令首词是 `podman`/`docker`/`distrobox`/`toolbox`/`nixos-container`/`systemd-nspawn` 时直接放行：容器内状态不在声明式管辖范围（容器里也没有部署 gate），宿主侧文件写入仍由 edit 判定与 `frozen_paths` 兜底。`distrobox enter dev -- rm -rf /` 因此不拦。

**17. 参数级规则与提示防抖。** `frozen_command_args` 在片段首词命中 key 后对整段跑 ERE，`unless` 命中即豁免——「命令本身无害、危险只在参数里」的形态都走这里：rm 的递归目标、pip 的系统安装（`.venv/` 豁免）、cargo/go/gem install、dd 的 `of=`、fdisk 族的 `/dev/`（`-l` 豁免）、npm/pnpm 的 `-g`/`link`（`ls`/`view` 豁免）、解释器内联删除根或家目录（`shutil.rmtree('/')`、`fs.rmSync('/')`）、`find` 从根或家目录直接 `-delete`/`-exec rm`。key 允许版本后缀（`python3` 覆盖 `python3.11`）。软提示用 `emit_throttled` 防抖：同一 key 30 分钟内只发一次，状态落 `$XDG_STATE_HOME/agent-gate/hint.<key>`；项目内 uv/venv 允许，只提示长期归宿是 `guix shell`。

参数级正则一律用字符类表达字面量（`[$]HOME`、`[.]venv`、`[(]`）：规则经 `awk -v` 传入，字符串上下文会把 `\(` 吃成裸 `(`，导致「未匹配的 (」致命错误。

Git 侧冻结的是**不可恢复**的丢失面：`reset --hard`、`reset --merge`、`restore .`、`clean`（`-n` 豁免）、`checkout .`/`-- .`/`-f`、`push --force`/`-f`/`--delete`/`--mirror`、`stash clear`/`drop`。刻意不加的三类：`git branch -D` 与 `git tag -d`（分支与标签删了还能从 reflog 找回）、`git worktree remove --force`（worktree 通常由 agent 自己创建并清理，且不带 `--force` 时 git 自身拒绝删除有改动的目录）。

rm 的目标边界同理，拦 `~`、`$HOME`、`/` 本身，以及 `/etc`、`/usr`、`/boot`、`/var/lib`、`/var/log`、`/gnu/store`、`/nix/store` 下的路径与通配 `*`；家目录与项目下的具体子路径（`~/build`、`~/.cache/x`、`$HOME/build`、`/tmp/x`、仓库内相对路径）全部放行。

**18. 全局层只加载一次。** `_find_anchors_files_near_to_root` 跳过 `$HOME/.agents/anchors.json`：它已作为全局层单独加载，cwd 在 `$HOME` 下时若再当项目层加载一遍，部署副本的旧规则会覆盖源侧改动。

**19. 下载即执行属可复现性破坏，全覆盖。** 从网络取来的内容直接交给 shell/解释器执行，内容不落地、无版本记录，且绕过任何审阅，故四个形态都拦：管道进 shell（`curl … | bash`）、管道进解释器 stdin（`… | python3 -`）、命令/进程替换（`bash -c "$(curl …)"`、`bash <(curl …)`）、下载到文件后同一条命令里立即执行（`curl -o i.sh … && bash i.sh`）。判据是「下载内容有没有被当作程序主体」：下载物当 stdin 程序则拦，当输入数据则放行——`curl … | python3 -c '…'`、`curl -o x.json && node -e '…'`、`curl … | jq .`、`bash -n` 语法检查都不算执行下载物。第四形态要求下载产物的文件名真的出现在后续 shell/解释器片段里，且该片段不是 `-c`/`-e` 内联脚本，避免「下载压缩包 + 跑本地脚本」与「下载 JSON + 用 node -e 解析」被连带误伤。容器前缀已在 0b 旁路，不受此约束。

**20. 块设备写入按重定向形态拦。** `dd` 的 `of=/dev/…` 已由 `frozen_command_args` 覆盖，这里补重定向形态：`> /dev/sdX`、`>> /dev/nvme0n1` 一类直接写裸设备会毁分区表或文件系统且无回退路径。负数与 fd 重定向不算（`2>`、`&>` 不命中），`/dev/null`、`/dev/shm`、`/dev/pts` 等伪设备不在匹配面。

**21. gate 规则源在 bash 侧与 edit 侧同等保护。** `anchors.json`、`anchors-lib.sh`、`gate-core.sh` 是护栏本体，edit 侧由 `check_meta_frozen` 与 `frozen_paths` 拦，bash 侧若不管，一句 `sed -i` 就把闸拆了。判定**按片段**做（整条命令只要有一个写片段碰到规则源就拦），豁免面按写法收窄：重定向目标是规则源时无条件算写（`cat >> anchors.json` 也拦）；纯变量赋值行（`G=~/.agents/gate-core.sh`）、`sed -n`（无 `-i`）、`bash -n`/`shfmt -d`、`shellcheck`、只读命令片段（`cat`/`grep`/`jq`/`diff`/`stat`/`readlink` 一类）、调用 gate 自身（`<gate-core.sh> bash|edit …`）都放行；`echo`/`printf` 只在带真输出重定向时算写；解释器内联代码（`python -c`、`node -e`）看写意图——出现 `write`/`rmtree`/`unlink`/`open(…,"w")` 才拦；`git` 只在检出/切换/还原/重置/清理/stash/rm/mv/apply/am/cherry-pick 时不豁免（commit/push 只是固化，不改内容）。容器前缀同样旁路。

**22. 参数级规则穿单层包装。** `frozen_command_args` 原本只认片段首词，于是 `bash -c 'rm -rf /'`、`timeout 10 rm -rf ~`、`xargs rm -rf /` 全都漏——而 `frozen_commands` 走的是整行词序列匹配，`sh -c 'git push --force'` 早就拦得住，两类规则的穿透能力不一致。现在首词属于 shell（`sh`/`bash`/`zsh`/`dash`/`ash`/`fish`）或包装器（`env`/`nohup`/`xargs`/`ssh`/`parallel`/`find`/`exec`/`timeout`/`nice`/`stdbuf`/`command`/`builtin`）时，把片段去引号重新切词，从真正的命令词起重组成子命令，再跑同一条 ERE。`find` 只在片段含 `-exec`/`-execdir`/`-delete` 时重组成立，故 `find . -name "rm -rf /"` 这类纯文本参数不误判。已知边界：只穿一层（`bash -c "bash -c 'rm -rf /'"` 的载荷首词仍是 `bash`），且 `bash -c 'echo rm -rf /'` 这类「引号内只有文本」的构造会误拦——与不变量 6 同类，属对抗性构造。

**23. 灾难级规则硬编，任何规则源都关不掉。** `mkfs` 族、`wipefs`、`blkdiscard`、`rm` 递归删根/家目录本身/系统目录/`.git` 元数据/通配、`dd` 写设备这五类由 `GATE_CATASTROPHIC_*` 常量提供，在 `check_frozen_commands` 里前置匹配。它们不在 `anchors.json` 里，也不受 `_meta_frozen`、`/run/agent-gate.off` 之外任何配置影响：全局规则源写坏、整个删除、或项目层试图放宽时，这几条仍然生效。数据层可以继续往上加更严的规则（ratchet 语义不变），但改不掉基线。判据是后果的形态——磁盘格式化与全局递归删除没有回退路径，不该交给可配置层；相对地，git 破坏类留在数据层（reflog 兜底，且项目级可能需要按仓库调整）。

**24. 自杀式进程匹配由静态模拟拦截。** agent 的 Bash 工具用 `bash -c '<整条命令文本>'` 承载调用，`pkill -f <模式>` 的模式必然出现在承载 shell 自己的命令行里，执行即匹配自身——这是结构性风险，不是手滑。`check_self_kill` 把片段按 shell 词法切成 token（单/双引号与转义感知），只取**命令位置**上的 `pkill`/`killall`/`kill`（`echo`/`grep`/脚本名后的文本不算；`command -v pkill` 是查询，不算），并穿一层 `sh -c` 载荷（`-c`/`-lc` 后一个参数再切词）。判据分三族：

- `pkill -f`：把模式当 ERE 对模拟承载命令行 `bash -c <命令文本>` 跑一遍，命中即拦。`-x -f` 要求完整命令行完全相等，承载命令行必带 shell 前缀，不会自匹配，直接放行；模式含 `$` 或反引号时运行时才展开，静态不猜、放行。
- `pkill`（无 `-f`）：模式按进程名匹配，对 `bash`/`sh`/`zsh`/`dash`/`ash`/`fish`/`ksh` 逐个跑 ERE（`-x` 时求完全相等），命中即拦。
- `killall`：名称默认精确比较（`-i` 忽略大小写），`-r` 时按 ERE；命中上述 shell 名即拦。`kill` 只拦 `0`（当前进程组，组内含本 shell）、`$$`（当前 shell）、`-1`（所有进程）；信号 0（`-0`/`-s 0`）只探测，放行，指向具体 PID 的一律放行。

安全写法照常放行：`pkill -f '[f]oo'`（模式不匹配自身字面）、`pkill -f '^/usr/bin/foo'`（锚定在承载命令行行首之外）、`pkill -x foo`（进程名不是 shell）、`sh -c 'echo pkill …'`（不是命令位置）。已知边界：模式依赖工具链 wrapper 的绝对路径或运行时变量时静态不可知（`pkill -f "$pat"`、`^/run/current-system/profile/bin/bash`），与不变量 6 同类，不做动态追踪。该检查只作用于 agent 的工具调用，不影响用户终端里手动执行的同名命令。

## 部署形态约束

`anchors-lib.sh` 的定位顺序是 `$HOME/.agents/anchors-lib.sh` 优先、`dirname $0` 同目录兜底。原因是 home-dotfiles 把每个文件复制成**独立** store 项，`gate-core.sh` 与 `anchors-lib.sh` 不落在同一个 store 目录，同目录查找在部署形态下必然落空；同目录兜底只在源码树或直链场景生效。

`anchors-lib.sh` 找不到或 `source` 失败时，`MERGED` 回退 `gate-core.sh` 内置的 DEFAULT——`frozen_commands` 只有 `["sudo"]`，其余字段全空、`builtin_rewrite: true`。同理，`load_merged_anchors` 返回失败也回退同一个 DEFAULT。hook 不因配置损坏整体失效是硬要求。

## 规则源：anchors 分层与 ratchet 合并

三层规则源，代码底层在 `anchors-lib.sh` 的 merge 程序里，各层按由远到近的顺序叠加：

1. **代码底层 DEFAULT**：`frozen_commands` 恒含 `sudo`，`frozen_command_args` 与其余字段空，`builtin_rewrite: true`。没有任何 `anchors.json` 时返回的就是它。
2. **内核常量（灾难级）**：`mkfs` 族、`wipefs`、`blkdiscard`、`rm` 递归删根/家目录/系统目录/`.git`/通配、`dd` 写设备这五类由 `gate-core.sh` 顶部的 `GATE_CATASTROPHIC_*` 常量提供，在 `check_frozen_commands` 里**前置**于第 3、4 层匹配（见不变量 23）。它们不是规则源的字段，任何 `anchors.json` 都关不掉。
3. **全局** `~/.agents/anchors.json`：跨工作区通用约束（冻结命令、交互式命令、敏感模式等），meta-frozen 人工维护。
4. **项目级** `<root>/.agents/anchors.json`：从起点向上逐层收集，**含 git 根后停止**（`_find_anchors_files_near_to_root` 最多上溯 64 层，到根目录也停）。收集时跳过 `$HOME/.agents/anchors.json`——它已作为全局层单独加载，cwd 在 `$HOME` 下时若当项目层再加一遍，部署副本的旧规则会覆盖源侧改动。

| 字段类型                                                                    | 合并规则                                                             |
| --------------------------------------------------------------------------- | -------------------------------------------------------------------- |
| 数组（`frozen_commands` 等 7 个）                                           | `unique` 并集                                                        |
| `sensitive_patterns`                                                        | 按 `.pattern` 做 `unique_by` 并集，同 pattern 重复时**远层条目保留** |
| 映射（`redirect_conventions`/`rewrite`/`path_hints`/`frozen_command_args`） | jq `*` 浅合并，近层覆盖远层                                          |
| `builtin_rewrite`                                                           | 布尔值由显式给出该字段的层覆盖，未给出的层不影响                     |

**只加不减**：项目层无法移除全局或代码底层的条目，近层要削弱某条只能加 `unless_inside` 条件豁免。任一层损坏或 jq 合并失败 → 回退 DEFAULT 并向 `~/.agents/.load-errors.log` 追加一行（`log_gate_error`，时间戳 + 扩展标签 + 位置 + 原因，标签沿用历史值 `crush-gate`），防静默吞错。

| 函数                                 | 语义                                                                          |
| ------------------------------------ | ----------------------------------------------------------------------------- |
| `load_merged_anchors [start_dir]`    | 合并全部层，stdout 输出合并 JSON；默认起点 `$PWD`                             |
| `find_git_root <dir>`                | 向上找含 `.git` **目录**的目录，最多 64 层；找不到返回入参本身                |
| `glob_to_ere <glob>`                 | glob → 锚定 ERE，见 §glob 语义                                                |
| `log_gate_error <ext> <where> <msg>` | 追加一行错误日志                                                              |
| `expand_tilde <path>`                | `~/` 前缀按 `$HOME` 展开（`gate-core.sh` 自己做等价展开，此函数当前无调用方） |

**库契约**：本文件是被 `source` 的库，不设 `-e`/`-u`/`pipefail`、不 `exit`、不依赖调用方未声明的环境状态；函数名前缀 `_` 表示内部实现；`_ANCHORS_LIB_LOADED` 幂等哨兵允许重复 source。`load_merged_anchors` 收集项目层用**进程替换**而非管道——管道右侧在子 shell 执行，`mapfile` 的赋值会丢失。

## glob 语义

`glob_to_ere` 输出锚定 ERE（`^...$`），对齐 pi-gate 的 `globToRegex`：

| glob           | ERE                 |
| -------------- | ------------------- |
| `*.lockfile`   | `^[^/]*\.lockfile$` |
| `dist/**`      | `^dist/.*$`         |
| `a?b`          | `^a[^/]b$`          |
| `**/*.so`      | `^.*[^/]*\.so$`     |
| `deep/**/file` | `^deep/.*file$`     |
| `a.b`          | `^a\.b$`            |

`**` 额外吞掉紧随其后的 `/`，因此 `**/*.so` 也能匹配根目录下的 `x.so`。`gate-core.sh` 在 `frozen_globs` 匹配时调用它：含 `/` 的 glob 对 git-root 相对物理路径 `RELP` 匹配，不含 `/` 的对 basename 匹配，且**仅在目标物理路径位于项目内（`INSP=1`）时生效**。

## 排障

- 看合并结果：`bash -c 'source ~/.agents/anchors-lib.sh && load_merged_anchors <dir>'`；加载失败会向 `~/.agents/.load-errors.log` 追加日志。
- 单条判定：`GATE_CWD=<dir> bash ~/.agents/gate-core.sh bash '<cmd>'`，直接看行协议输出；写入判定把待检内容接在 stdin 上跑 `edit <file>`。
- 「命令在禁用列表里却没被拦」：先确认是不是 §设计决策与不变量第 6 条列出的明确放弃形态，再确认冻结词是否落在命令位置。
- 「命令被误拦」：冻结匹配走的是剥引号后的片段流，引号内的 `;`、反斜杠都会变成边界；用上面的单条判定命令对比改前改后输出。
- 「pkill 被拦」：`pkill -f <模式>` 的模式会匹配承载 shell 自身（其命令行包含整条命令文本），按提示改用 `pgrep -af` 确认 PID 后 `kill <pid>`，或写成 `[f]oo` / `^/usr/bin/foo` 一类不自匹配的形态；确需原样执行请人工在终端跑。
- 敏感模式明明存在却不命中：字符类里的 `\s` 被 GNU grep 当字面 `\` 与 `s` 处理，`[^"'\s]{8,}` 因此额外排除了值中的字母 `s`——写模式时用 `[^"'[:space:]]` 之类。
- 判定整体放行：`stat /run/agent-gate.off`，存在即全放行且 agent 侧无任何提示。
- **用临时 `HOME` 跑用例时，`GATE_CWD` 必须指向中性目录**：`_find_anchors_files_near_to_root` 从 cwd 向上找项目层规则的停止点是 git root，临时 `HOME` 之外的真实家目录不受它保护。cwd 落在 `$HOME` 子树下时，部署在 `~/.agents/anchors.json` 的**旧版**规则会被当成项目层再加载一遍，与新规则 ratchet 合并——于是测出来的拦截既不是旧版也不是新版的行为。回归脚本里 `GATE_CWD` 一律给 `mktemp -d` 的空目录。
