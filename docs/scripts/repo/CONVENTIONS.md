<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# 脚本编写与维护规范

本仓库所有自研脚本（`blueprint.scm`、`tools/`、`dotfiles/` 下的入口与钩子、`source/config.org` 内嵌脚本、`tools/linux-setup/`）统一遵循本规范。目标：人类读者打开脚本能直接读懂代码本身，背景知识、历史与设计理由一律进文档。

## 1. 注释与文档的分工

代码里**只保留最关键的注释**，其余内容写进文档。

脚本内允许保留：

1. shebang、SPDX 版权头、编辑器/解释器指令（如 `-*- lexical-binding: t -*-`）、lint 指令（`# shellcheck disable=...`，须附简短理由）。
2. 文件头：一行用途说明 + 一行文档指针，例如：

   ```bash
   # toolbox — 自研工具目录（fzf 浏览、运行、对账）
   # 文档：docs/scripts/repo/toolbox.md
   ```

3. 仓库规则强制要求的头注释（见 `dotfiles/mutable/AGENTS.md` 的入口准入规则）：`*-acp` 入口的约束来源、「拦截即覆写」分发与原生行为的直调路径。压缩到 1–2 行即可。
4. **不写就容易改出 bug** 的「为什么」：安全不变量、反直觉的变通、顺序依赖。每处 1–2 行，可附文档章节指针（`见 docs/scripts/<分组>/<name>.md §实现与约束`）。
5. 超过约 300 行的文件可保留单行分节标记（`# --- 子命令分发 ---`），不使用多行横幅。
6. Scheme / Emacs Lisp 的 docstring 属于接口文档而非注释，保留但压缩为一句话摘要。

必须移出代码、写进文档的：用法说明与示例、历史沿革、方案对比、调用链解释、数据格式说明、逐行复述代码行为的注释。

## 2. 文档位置

| 脚本来源                       | 文档位置                                                                                                   |
| ------------------------------ | ---------------------------------------------------------------------------------------------------------- |
| 本仓库脚本                     | `docs/scripts/<分组>/<name>.md`；同族合并为一篇，索引见 `docs/scripts/README.md`                           |
| 已有专题手册的脚本             | 沿用原手册（如 `docs/operations/emergency-blue.md`、`docs/operations/rescue-chroot.md`），索引直接链接过去 |
| `source/config.org` 内嵌脚本   | 不进 `docs/`，写在代码块旁的 org 正文里（见 §5）                                                           |
| `tools/linux-setup/`（子模块） | 该仓库自己的 `docs/`，保持子模块自包含；父仓库索引链接过去                                                 |

命名与归并：

- 文件名取脚本名去掉扩展名；重名时加来源前缀（如 `wireplumber-force-unmute.md`）。
- **同族同构脚本合并为一篇**，族文档用 `## <脚本名>` 分节，脚本头注释的指针相应写成 `docs/scripts/<分组>/<族文档>.md §<脚本名>`。判定标准是「共享同一套前置信息、拆开后每篇只剩模板」：同一程序的多个模块（如 tmux sidebar 的 `sidebar/*.scm`）、一族一次性助手（如 `bootstrap.sh` / `build-image.scm` / `gen-partial.scm`）、一族小函数（如 fish 自定义函数）。体量大到自成子系统、或属另一体系（如注入决策核与拦截决策核）的不合并。
- **反向合并**：读者被迫在两篇之间来回跳、且两篇内容已互相复述时，并进主线那篇（`anchors-lib.md` 并入 `gate-core.md`）。
- 文档描述的源码被删除时，文档一并删除——不保留无源码可校的存档。

## 3. 文档模板与排版

```markdown
<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# <脚本名> — <一句话用途>

<源码路径> · <部署方式> · <调用方>

## 用法

## 实现与约束

## 排障（可选）
```

族文档：标题行与元信息行写一次，之后每个脚本一个 `## <脚本名>`；共用协议、差异对照提到族首的公共小节，不要在每个脚本下重复。

排版规则：

1. **段落写成单行，禁止手动折行**。让编辑器软折行随窗口宽度走，不要在源码里切断句子——切断后 diff 变成噪音，grep 也搜不到完整语句。
2. 命令与输出协议用代码块或表格，不用散落的行内反引号拼接。
3. 表格不超过 5 列；一行能说完的不建表。
4. 不留空壳小节。凑不出内容的「依赖」「工作原理」直接删掉，依赖并进元信息行。
5. **不设变更记录**。文档只写当前状态，历史由 git 管理：不写日期化的「某日新增/删除/改为」，也不用「此前/原先/旧版」叙述已不存在的方案。目录迁移、方案替换一律写成现状陈述（现在是什么、为什么这样），不交代沿革；只有仍会复发的历史事故保留为一行排障线索，写触发条件与症状，不写日期。
6. 只写可以从代码、上游文档或实测确证的内容，不臆测历史原因。
7. 文档里引用的命令、路径、退出码必须与源码对得上；源码变了就改文档，不留过时说法。
8. 排版交给 `blue format <文件>`，别手工调：标点与中英间距走 `doc-punct.py`，表格列宽、列表缩进、末尾换行走 prettier（编排见 [doc-format.md](doc-format.md)）。两级都不折正文，所以第 1 条的单行规则不会被工具推翻。

### 章节标题是跨文件契约

源码注释常按名字引用文档章节（如 `gate-core.md §设计决策与不变量`、`sidebar-toggle.md §宽度策略`）。Markdown 锚点只是文字，没有校验，标题一改指针就静默悬空。因此：

- **§ 锚点一律带空格分隔**，不用 `.` 或 `-` 连接（只有仓库内多词 id 如 `agent-ops`、`dsh-sandbox` 例外）。
- 重排标题或拆并文档前，先 `rg -n 'docs/scripts/\S+\.md §|\.md §' --hidden` 把所有引用捞出来逐一核对；顺带修正**已经悬空**的旧引用。
- 合并文档时优先选**沿用旧文件名**的那篇做族首，把被合并的脚本写成它的 `## <脚本名>` 小节，可让大部分指针原地继续有效。

## 4. 可靠性要求

### Bash

- 默认 `set -euo pipefail`。刻意不用 `-e` 的脚本（如 `gate-core.sh`：单项检查失败不能中断后续检查）在文件头用一行写明理由。
- 被 `source` 的库文件（`*-lib.sh`、`anchors-lib.sh` 等）**不修改**调用方的 shell 选项，也不 `exit`。`theme-common.sh` 是 `exec` 的可执行入口而非库，不受此条约束。
- 所有变量展开加引号；命令行参数用数组传递；避免 `eval`，确需使用时注释理由。
- 统一的 `die` / `warn` 辅助函数：错误写 stderr、带脚本名前缀、非零退出。
- 非基础依赖（`jq`、`yq`、`fzf`、`age` 等）在入口处用 `command -v` 检查并给出可操作的报错。
- 临时文件用 `mktemp` + `trap` 清理；改写配置文件时先写临时文件再 `mv`（原子替换）。
- 帮助文本写在 `usage()` 的 heredoc 里，**不**从脚本自身的注释截取。CLI 类脚本支持 `-h` / `--help`。
- POSIX `sh` 脚本保持 POSIX，不引入 bash 语法。
- `set -e` + `pipefail` 下的已知陷阱（本仓库都真实踩过）：
  - `x=$(grep … | head -1)` 在无匹配时会中止脚本：无匹配属正常情况时写成 `… || true`。
  - 以 `[[ 条件 ]] && cmd` 作为函数或脚本的最后一条语句，条件为假时返回非零：改写成 `if`。
  - `A && B || C` 不等于 if-else（B 失败时也会跑 C）：改写成 `if`。
  - 经 `$(func)` 调用的函数，菜单和提示要写到 stderr，否则会被吞掉并混进返回值。
  - 被 `head` 截断的长输出管道，用 `while …; done < <(cmd | head -n N)`，避免 SIGPIPE 触发 pipefail。
- 格式：`shfmt -i 2 -ci -bn`；检查：`bash -n` 与 shellcheck（`uvx --from shellcheck-py shellcheck`）零告警，确需豁免的逐条 `disable` 并写理由。

### Fish

- `fish --no-execute` 通过；用 `fish_indent` 格式化。
- 函数用 `argparse` 解析参数，`-h/--help` 输出用法；错误写 stderr 并 `return 1`。

### Guile Scheme

- 方括号与圆括号语法等价，但**只用于「否则会出现两个连续左括号」的语法位置**（[R6RS 附录 C](https://r6rs.org/final/html/r6rs-app/r6rs-app-Z-H-5.html#node_chap_C)）：`cond` / `case` / `guard` 子句；`let` 体系与 `do` 的变量绑定；`case-lambda` / `syntax-rules` / `syntax-case` 子句；Guile 扩展 `match` / `match-lambda` 子句。示例：`(cond [(eof-object? c) #f] [else ...])`、`(let ([x 1]) ...)`。普通函数调用、lambda 参数表、quote 数据等位置一律用圆括号。`source/config.org` 内嵌块与 `blueprint.scm` 同此规范。
- 顶层定义按「常量 → 工具函数 → 业务逻辑 → 入口」排列。
- 由 `operating-system`、`home-environment`、activation、Shepherd、udev、NetworkManager dispatcher 或 Live ISO 直接调用，或直接操作系统服务、内核 `sysfs`、挂载、nftables 的自研脚本必须用 Guile 实现。优先使用 `program-file`、gexp 与 `file-append` 注入依赖，避免在运行时依赖 `PATH`、shell 解析或手工拼接命令行。
- 这类脚本的迁移必须保留原有调用方的参数、stdout/stderr 约定、退出码和失败语义；需要调用外部程序时使用 `system*`、`open-pipe*` 或 Shepherd/service API，并为新增模块声明 `#:modules`。验证同时覆盖 Scheme 求值、生成的 service 配置和脚本主路径/失败路径。

### Emacs Lisp

- 文件首行 `lexical-binding: t`；`emacs --batch` 字节编译无警告。
- 验证 `tools/*.el` 时走生产路径（blueprint 的 `%run-elisp`：`guix time-machine -C source/channel.lock -- shell emacs-minimal -- emacs …`）：`~/.guix-home/profile/bin/emacs` 包装器会吞掉子进程的退出码。
- 在 temp buffer 里 `write-region` 时显式绑定 `coding-system-for-write`（如 `'utf-8-unix`），否则会回退到 locale 默认编码。

### Python

- `python3 -m py_compile` 通过；`uvx ruff check` 零告警。

## 5. `source/config.org` 内嵌脚本

`config.org` 是文学式配置，解释工作交给 org 自身的文档结构：

- 每个内嵌脚本所在的标题下，用 org 正文说明用途、运行时机、依赖与不变量；需要结构化元数据时使用标题的 `:PROPERTIES:` 抽屉（已有 `CUSTOM_ID` 约定）。
- 代码块用 `#+NAME:` 命名，必要时加 `#+CAPTION:` 一句话说明。
- 代码块内原则上不写解释性注释，机制说明、不变量与注意事项一律移入块旁正文；仅允许保留极简分节标签、按需启停的 `;; <<ref>>` 开关、目标配置文件头注释与必要的 shebang。
- 遵循 `source/AGENTS.md` 的 org 写法与 `/unslop` 平实表达规范：`=code=` 与 `~code~` 两侧留 ASCII 空白或标点，全角标点，禁用破折号 `——` 与空洞修辞。
- 验证：`blue check` 与 `blue --dry-run rebuild`；并把改动前后的 tangle 产物逐文件 diff，确认差异只在注释与预期改动。

## 6. 接口变更

允许为可靠性做破坏性改动，但同一次改动内必须同步：

- 所有调用方（`rg --hidden` 全仓搜索脚本名，含 niri / tmux / fish 配置、`config.org`、其他脚本）；
- fish 补全 `dotfiles/immutable/terminal/.config/fish/completions/<name>.fish`；
- toolbox 清单 `dotfiles/mutable/tools/toolbox/.local/share/toolbox/tools.yaml`（`usage` / `args` / `help_cmd`）；
- 相关 `AGENTS.md` 与文档里的用法、旗标、行为描述直接改成新状态（不另写变更条目）。

跨语言协议保持稳定：`gate-core.sh` 的 CLI 与 stdout 行协议、`context-select.sh` 的输出格式、`tools/*.el` 与 `blueprint.scm` 之间的输出协议、各 agent 宿主规定的钩子协议。这些协议横跨本次改动不会一起重读的调用方，破坏它们的代价远大于顺手重构的收益。

## 7. 验证方法

1. **基线**：改动前把 HEAD 版本（`git show HEAD:<path>`）复制到 `/tmp/<任务名>/head/`，改动后的版本放在 `new/`。
2. **用例**：覆盖帮助、参数错误、主路径和主要失败路径；安全相关脚本还要覆盖文档「设计决策与不变量」里的每一条，命中和未命中都要有。
3. **沙箱**：
   - 外部命令用 PATH 桩：把 argv 追加写进日志后返回预设结果。
   - `HOME` 指向临时目录，其中复制真实规则文件（如 `anchors.json`）以保证用例贴近实际。
   - tmux 用 `tmux -L <name> -f /dev/null`，结束后 kill 掉。
   - 需要 Emacs server 时使用独立的 socket 名。
4. **比较**：同一组用例分别跑新旧两版，归一化临时路径、时间戳、PID 后 `diff -r`。stdout、stderr、退出码、桩日志、生成的文件都要比。
5. **完成判据**：差异为空，或每一处差异都能归因到本次改动，并在提交消息里说明。
6. **静态检查**：§4 里对应语言的检查全部通过；`config.org` 额外对比改动前后的全部 tangle 产物。
7. **部署位置陷阱**：
   - `gate-core.sh` 优先加载已部署的 `~/.agents/anchors-lib.sh`：测试源码版本时用临时 `HOME`。
   - `blueprint.scm` 以 cwd 为 `%repo-root`：放在仓库副本里测试。
8. **即时生效的文件**：`dotfiles/mutable/` 下的包由 Stow 直链仓库源码，`blueprint.scm` 由 `blue` 从 cwd 加载——两者改源即生效，用户的下一次调用就用上了未验证的新版本。先在 `/tmp` 副本上跑完本节的基线、用例、沙箱与比较，通过后再一次性换回，别把半验证状态留给用户。

## 8. `blueprint.scm`（blue 本体）

`blue` 从 cwd 加载仓库根的 `blueprint.scm`，改动立刻对用户的下一次调用生效，因此本节的每次改动都按 §7.8 在副本上先验证。

dry-run 必须真的无副作用——否则 `blue --dry-run rebuild` 承诺的「不写入系统」就是假的：

- 新增副作用一律走 `%run`：它是唯一允许直接启动子进程的地方（[blueprint.md](blueprint.md) §1），`blue --dry-run` 下只打印 argv 不执行，不要绕过它自行 `popen` / `system`。
- 确需在 dry-run 下真跑（tangle、括号检查这类纯读操作）才传 `#:real? #t`，并写明理由。
- 管道读取 `%pipe->lines` / `%pipe->string` **不经** `%run`，dry-run 下也真跑：只读用途（`git status` / `git ls-files` / `grep` / elisp 块导出）可直接用；有副作用的必须像 `%update-guix` 那样手动判断 `dry-build?` 并改走 `%print-preview`。
- Scheme 侧的直接副作用（如 `delete-file-recursively`）必须显式守 `dry-build?`：`clean-artifacts` 的目录型目标漏掉守卫时，`--dry-run` 会真删目录。
- 所有 `guix` 调用走 `%guix`，它内部包一层 `guix time-machine --channels=`（默认 `source/channel.lock`）；直接调 `guix` 会用未锁定频道构建。

旗标语义与每条命令的 dry-run 行为见 [blueprint.md](blueprint.md)。
