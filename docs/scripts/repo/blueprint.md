<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# blueprint.scm — blue 任务运行器（项目主入口）

`blueprint.scm`（仓库根）· 不部署（`blue` 以**当前工作目录**为项目根加载本文件）· 调用方：用户与 agent 经 `blue <命令>` 调用；单命令用户视角的用法以 `blue list` / `blue help <命令>` 为准，help 文本即接口契约

`%repo-root = (getcwd)`，全部路径常量由此派生，因此必须在仓库根运行 `blue`。本篇面向维护者。

## 结构地图

文件按「从底层到上层」分节，源码中有对应单行节标（`;;; --- §N ---`）：

| 节  | 内容                                                               |
| --- | ------------------------------------------------------------------ |
| §0  | 路径常量（`%repo-root` 及其派生绝对路径，集中于此方便整体迁移）    |
| §1  | 子进程执行：`%run` 及 guix / emacs 包装（唯一直接子进程出口）      |
| §2  | 文件与管道 I/O：原子写、shell 拼接、管道读取                       |
| §3  | 括号平衡检查：手写词法扫描 + 统一报告                              |
| §4  | 存档 Org 的块读写与检查（不是部署输入）                            |
| §5  | 密钥扫描：`secret-scan` 的实现                                     |
| §6  | 目录树生成器：`structor` 的实现                                    |
| §7  | GNU Stow 包装：`stow` / `stow-all` 的实现                          |
| §8  | 命令定义：每条 `blue <指令>` 的实际逻辑                            |
| §9  | 入口点：`(blueprint ...)` 把 buildable / testable / 命令注册给框架 |

## 与 blue 框架的接口

`blue build` / `blue check` / `blue clean` 是 blue 框架的**内建命令**；本文件用两个类告诉它们「建什么 / 测什么」：`<org-config>`（继承 `<buildable>`）输入 `source/config.org`、输出 `tmp/config.scm`，构建动作是 ob-tangle；`<paren-check>`（继承 `<testable>`）不接 tangle，直接解析 config.org 逐块做括号检查（定位到块名），再兜底检查 `source/channel.scm` / `information.scm` / `manifest.scm`，产物 `tmp/config.scm.check` 仅是占位标记。

§9 的 `(blueprint (buildables …) (testables …) (commands …))` 完成注册；命令清单由 `%command-categories` 单表同时驱动 `blue list` 展示与注册。

## 关键不变量（改动前必读）

1. 子进程通过 `%run` 或 `%run/soft` 等封装运行。部署命令预演只允许运行 `apply.scm --print …` 的参数检查；ISO 预演也会检查锁。
2. **管道读取（`%pipe->lines` / `%pipe->string`）不经 `%run`，dry-run 下也真跑**。只读用途（git status / git ls-files / grep / elisp 块导出）可直接用，`%run-elisp` 走的就是这条；有副作用的管道命令必须像 `%update-guix` 那样手动判断 `dry-build?` 并改走 `%print-preview`。
3. **配置部署必须锁频道**：System 与 Home 调 `apply.scm`，镜像构建由 `%guix-command` 套 `guix time-machine --channels=source/channel.lock --`。
4. **tools/_.scm 与 tools/_.el 必须跑在 guix / emacs 子进程环境**：blue 自身的 Guile 进程没有 guix 模块树，直接加载频道文件会因 `openpgp-fingerprint` 宏展开报 unbound variable。`%guix-command`（`guix repl`）与 `%emacs-command`（`emacs-minimal`）是两条既定通道。
5. **`%emacs-command` 用 `env -u` 清掉五个 `EMACS*` 变量**（`EMACSLOADPATH` / `EMACSDATA` / `EMACSDOC` / `EMACSPATH` / `INSIDE_EMACS`）：blue 可能运行在用户 emacs 的环境中，这些变量会污染子进程的 load-path / data。
6. **改源 ≠ 生效**：`~/.config/<app>/` 指向 `/gnu/store` 只读副本，改完 `dotfiles/immutable/` 要 `blue home` 才同步；`dotfiles/mutable/` 是 stow 直链，改源即生效。
7. **块读写协议是跨语言契约**：`tools/block-*.el` 的 stdout 格式（`>>>` / `<<<` 记录分隔、`lang=` / `noweb=` 行、body 纯文本）由 `%extract-all-blocks` / `block-show` / `block-replace` 消费，改格式须与 [org-block-tools.md](org-block-tools.md) 同步。

除 `%run` 与管道之外，Scheme 侧的直接副作用（如 `delete-file-recursively`）也必须显式守 `dry-build?`——`clean-artifacts` 的目录型目标由 Scheme 直接删，漏掉这条守卫会让 `--dry-run` 真删目录。

## 部署入口

在仓库根执行 blue；不需要 blue 时直接运行 `./apply.scm`。脚本自行定位仓库根，用 Guile 读取 `source/channel.lock`，拒绝无锁、空锁或没有固定提交的频道。不运行配置生成器，不碰仓库的 tmp 目录或未提交文件。

| blue 命令                | 独立命令                                     | 作用                                                                                                                             |
| ------------------------ | -------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------- |
| `blue rebuild`           | `./apply.scm reconfigure`                    | 读取实际存在的系统世代号；超出最新 20 个才请求修剪，排除当前代与 0。随后部署 config.scm（含内嵌 Home），成功后更新 locate 索引。 |
| `blue prebuild`          | `./apply.scm build`                          | 只构建，不激活；blue 对非信号失败最多尝试 5 次，间隔 30 秒，直接执行脚本只试一次。                                               |
| `blue home`              | `./apply.scm home`                           | 当前用户应用 home.scm，不提权。                                                                                                  |
| `blue init`              | `./apply.scm init /mnt`                      | 由操作者先核对盘和挂载；/mnt 不是挂载点时拒绝。                                                                                  |
| `blue build-iso [变体…]` | 见 [ISO 指南](../../operations/iso-build.md) | 读取 iso/ 下的声明，经锁定的 guix repl 调用 tools/build-image.scm。                                                              |

本机使用 `--allow-downgrades --fallback`，仅 System 另有 `--no-kexec`（避免 elogind 重启挂起）。限制世代数是为了留出 limine 在 ESP 上重建 UKI 的空间。blue 的部署预演传 `--print`，只打印最终 argv；真正的依赖预检用 `./apply.scm dry-run [system|home]`。

## 各命令组要点（§8）

### 编辑（Org 块级）

- **block-show** 抽取命名块到 `tmp/block-<名>.scm`（前两行 `lang` / `noweb` 标记，第三行起 body）并打印路径。
- **block-replace** 用 BODY-FILE 替换块并原子写回 config.org；scheme 块自动 tangle + 括号检查验证。**dry-run 直接报错**——写 config.org 与 dry-run「不写入」承诺冲突，故在入口处整体拒绝而非半途留产物。
- 块名白名单逐字符要求 `char-alphabetic?` / `char-numeric?` 或 `-`、`_`：`../` 与空白因此被拒，因为 name 既拼进输出路径、也交给 elisp 做正则匹配。
- elisp 子协议与故障排查见 [org-block-tools.md](org-block-tools.md)。

### Guix 频道（update / pull）

- **pull**：`guix time-machine --channels=channel.lock -- pull --channels=<lock绝对路径> --allow-downgrades --fallback`。pull 自身也显式吃 lock——不依赖 `/etc/guix/channels.scm` 的部署时序（它由系统 reconfigure 从 lock 生成，`blue update` 刷新 lock 后到下次 rebuild 前一直是旧 pin），用户 profile 直接对齐仓库锁。
- **update**：`--guix` / `--sub` 两侧可独立指定，不带参数时两侧全刷（子模块先于锁刷新，bump 提交落在 lock 提交之下）；`-c NAME` 单频道刷新、`-C COMMIT` pin 到 commit，组合约束在 `%update-scope` 的 match 里逐条给出中文报错。guix 侧更新完成后自动链一次 pull（对齐 profile 到新 lock）。
- 频道刷新会逐个 fetch 频道仓库，单次拉取失败（guix 报 `git-cli-error`，常见退出码 128）就会带走整次 update，因此 describe 由 `%describe-channels` 重试：最多 3 次、间隔 30 秒，每次失败在 stderr 告警；三次都失败才退出，`channel.lock` 保持原样（`%subprocess-fail!` 的提示会指明这一点）。刷新前先打一行提示：最新频道版本的 Guix 需先构建或下载，可能数分钟无输出。
- `%partial-channels-file` 生成「目标频道可变定义 + 其余按 lock pin」的临时 channels 文件（`guix repl` 跑 `tools/gen-partial.scm`，契约见 [blue-helpers.md](blue-helpers.md) §gen-partial.scm）；随后 `guix time-machine --channels=<临时文件> -- describe --format=channels` 的输出原子写回 `channel.lock`。**dry-run 分支不生成临时文件、直接返回 `%channel-scm` 原件**，只打一行 `[预演]`——让后续 dry-run 分支有可用的 channels 参数可传。
- **`%update-guix` 里的 describe 是捕获 stdout 的管道命令，不走 `%run` 短路**——dry-run 分支在此手动 `%print-preview`，是「管道不短路」不变量的典型用例。
- `%commit-lock` 只在 `git status --porcelain` 显示锁文件有变化时才 `git commit -S`：单频道刷新常无新版本，空提交的非零退出会让 `%run` 误报失败；dry-run 下直接视作有变化以保留 commit 预演输出。

### 子模块（sub-update / sub-push / push）

- **sub-update**：逐个子模块 `git fetch origin` + 快进（detached HEAD 直接 checkout `origin/main`，在分支上则 `merge --ff-only`）——本地领先/分叉立即跳过，保住「有提交还没推」的现场。gitlink 有变化时自动在父仓库提交一条 `chore(submodules): bump 子模块`（复用签名降级范式；走 `%commit-paths` 只提交这些路径，不吞用户暂存区的其他内容）。`blue update` 默认执行（`--sub` 单独指定）；离线或单模块失败只 stderr 告警，不阻塞其余步骤。安全边界：未 init、脏工作区、非快进一律跳过。
- **sub-push**：只推自有仓库（URL 含 `/ShineBreaker/`），`git push origin HEAD:main`；别人的仓库（URL 非 `/ShineBreaker/`）与脏/未 init 的子模块跳过。只推子模块自身，父仓库推送仍由人工决定。
- **push**：一键收尾 = `sub-push` 的推送逻辑 + 父仓库 bump + 父仓库推送。子模块推送成功后，若其 HEAD 与父仓库 gitlink 不一致，用 `%commit-paths` 提交 `chore(submodules): bump 子模块`——只把这几条路径交给 `git commit -- <paths>`，不吞用户已暂存的其他内容（整暂存区提交会一并带走，故不做）。推送失败的子模块**保留旧 gitlink**，避免父仓库指向远端不存在的提交。主仓库未提交改动一律不提交、也不阻止推送；任一项失败以非零退出码汇总。dry-run 下所有 git 写操作走 `%run` 预演。
- `%submodule-list` 用 path / url 两条 `git config --get-regexp` 查询按 submodule 名拼对：名字可含 `.`（`.agents/skills/guix-skills`），单条 url 正则会漏；且名字 ≠ path（"appimage-run" 的 path 在 dotfiles/ 深处）。
- `%run/soft` 是 `%run` 的软失败变体（返回退出码不终止 blue），专供上述容错循环；rebase 类「半途失败需要人介入」的操作仍走 `%run` 硬失败。

### 维护

- **resign**：`git log --pretty=%H+%G?` 找 `origin/main..HEAD` 内未签名（`%G?=N`）且作者邮箱为自己的提交，`git rebase --exec 'git commit --amend --no-edit -S' --onto <base> <base> HEAD` 逐个补签。显式传 BASE 可越过未推送边界（重写已推送历史，后果自负）。E（过期）/B（坏）签名只报告不重签；签名失败时 rebase 停在半途，`%run` 以非零退出中止 blue 并保留现场，`git rebase --abort` 回退。
- **clean-artifacts**：按需单独执行。部署不会替用户清理工作区。
- **gc**：删旧 system/home 世代 → `guix gc` → 删 ESP 上 `OLD-*.EFI`。`%run` 经 popen 直 exec、无 shell 展开，所以 `OLD-*` 要在 Guile 侧 `scandir` 收集后逐个 `sudo rm`。ESP 挂载点是 `/efi`（limine-efi-removable-bootloader 的 targets），旧命令里的 `/boot/EFI/Guix` 在这台机器上并不存在——`blue help gc` 的 synopsis 仍写旧路径，以实现为准。
- **format**：委派 `tools/doc-format.sh`，两级编排（标点 → Markdown 结构，见 [doc-format.md](doc-format.md)）。注意 `format-command` 自己走 `%run`，`blue --dry-run format` 只打印 `[预演] bash …/doc-format.sh` 而**不执行脚本**；只报告不写盘要用 `blue format --check`，它有待处理项即退出 1。
- **structor**：见下节。
- **reuse**：`reuse annotate` 批量补 SPDX 头，走 `%run`。

### structor（§6）

每个 AGENTS.md 用标记对圈定自动生成区：

```
<!-- structor:begin depth=N -->   ← depth=N 可选，覆盖默认深度
... 自动生成的树 ...
<!-- /structor -->
```

- **可见性 = git 驱动**：对每个 target 所在目录跑 `git ls-files --cached --others --exclude-standard`；条目可见 ⟺ 列表里有等于它或以 `<它>/` 为前缀的路径。根 + 嵌套 `.gitignore`、submodule gitlink 自动正确。git 管不到的两类另行硬跳：AGENTS.md（树所在文件不能列自己）与 `*.swp`（可能被 git 跟踪的交换文件）。
- 深度优先级：标记内 `depth=N` > `ORG_STRUCTOR_DEPTH` > 默认 4；`ORG_STRUCTOR_DRY=1`（或 dry-run）只打印不写。
- target 枚举扫全仓库 `AGENTS|README` .md，排除 `.git/`、`disable/`、`tmp/`、`.blue-store/`、`.agents/`；无标记的文件跳过。写回走 `%write-file-atomically`。

### Stow（§7）

- `dotfiles/mutable/` 用 GNU Stow 直链仓库源（改源即生效，无需 `blue home`），与 `dotfiles/immutable/`（Guix Home stow，store 只读副本）互补，适合频繁手改且需 git 备份的配置。
- **包身份由标记文件显式声明**：`<PKG>/.stow-package` 存在即该目录是包（`stow-all` 枚举依据）；`<PKG>/.stow-folding` 对该包 opt-in 整目录折叠。启发式判包（「目录内含 dot 条目」）会被分组目录里的 dot 杂物（`.gitignore` 等）误触发、也会漏掉尚未放内容的空包，故用显式声明。
- 无标记目录只可能是分组容器，下钻一层找带标记子包；`group/pkg` 名字在 `%stow-split-pkg` 把分组前缀并入 `--dir`，stow 本身永远只收一级包名（GNU Stow 不保证接受带斜杠的包名）。
- 默认 `--no-folding`（目标目录保持真实目录、逐文件软链）保护应用运行时产物（logs/、state.db 等）不污染源；`--ignore=\.stow-(folding|package)$` 始终带上，标记文件本身永不部署到 `$HOME`（多包同名标记会冲突）。

### 校验 / 帮助

- **secret-scan**：对 `dotfiles/immutable`（可改 DIR）跑 18 条凭据正则（PAT、API key、私钥头、通用 `password=` 等），命中打 `[HINT]`；默认找到即 error 供 CI 卡点，`GUIX_SECRET_SCAN_FAIL_ON_FIND=0` 降级为警告。只报 <1 MB 文件避免误报二进制/大文件；裸参数可追加正则。
- **list / help**：`%command-categories` 是命令分类单一清单，同时驱动 `blue list` 展示与 §9 注册；**必须定义在全部命令之后**——quasiquote 在定义求值时刻就取各命令变量的值。

## 内部实现注记

- `%subprocess-fail!` 用 `primitive-exit` 而非 `error` / `exit`：blue 框架会给异常打整套 backtrace，而「子进程非零退出」是预期内失败，堆栈无诊断价值。`popen` 返回原始 wait status（退出码在高位），须 `status:exit-val` 解包后再交 `primitive-exit`，否则低 8 位截断后失败也报 0。
- `%write-file-atomically`：`mkstemp!` 写 `file.XXXXXX` 再 `rename` 覆盖，异常清理临时文件——config.org / channel.lock / AGENTS.md 等关键文件绝不停留在「写一半」。
- `%shell-quote` / `%shell-command`：POSIX 单引号转义（`'\''` 切断重开），拼进 shell 字符串前逐参数 quote。
- 括号检查（§3）是手写词法扫描而非 guix `read`：config.org 的块含读取器宏（unquote 等），read 报错定位差。栈式配对要求 `[`/`(` 严格同类（`[` 配 `)` 算错）；跳过字符串字面量与 `;` 注释。**字符串未闭合不会单独报错**（emergency-blue 的 awk 移植版额外覆盖此点，见 [docs/operations/emergency-blue.md](../../operations/emergency-blue.md) §7）。
- `%check-config-blocks` 只查 `scheme` 块（fish/bash 是嵌在 scheme 字符串里的内容）；`main` 块也查——`<<ref>>` 占位本身括号平衡。失败不立即中止，让用户一次看到所有错误。
- `%pipe->string` 在非零退出时先把已捕获的 stdout 转发到 stderr 再报错——`blue block-show <不存在的块>` 因此能直接看到 elisp 的 `[ERROR] 未找到代码块`，而不是只有一行「命令执行失败」。
