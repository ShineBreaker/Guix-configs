# G4 批次二验证报告：D1/D2 六个进程内 lambda 外置

- 仓库分支：`migration/pure-scheme`
- 变换文件：`lib/system/fs-services.scm`（cleanup-/tmp、trash-utab）、`lib/system/hardware.scm`（ppd-profile-init、zswap-zstd）、`lib/system/services.scm`（lock-root-password、user-password）
- 脚本资产：`files/scripts/{cleanup-tmp,trash-utab,ppd-profile-switch,zswap-zstd,lock-root-password,user-password-apply}`
- 日期：2026-12-05
- 验证纪律：`STRUCTURE.md` 五点五节第二层与五点六节裁决。批次一的 system drv 基线为 `pbvj95d423zb6khw6akjfz6hb5kp7xvx-system.drv`（store `fiprx2ky…`），本次变换后的 system drv 为 `xjj8lipgibzyg0dfz4wy1a48ji3i3ij6-system.drv`（store `35h0whbs…`）。

## 1. 变换内容

六个一次性服务的 `start` 从进程内 lambda 改成直接 `make-forkexec-constructor`；`with-imported-modules` 与 `(modules …)` 移除，脚本自带 `use-modules`；日志字面量写入 `/home/brokenshine/.local/state/shepherd/<名>.log`；`#:environment-variables (environ)` 按裁决 A 保留，保持原 lambda 内 `system*` 子进程的继承环境。

- **D1**（原实现无进程）：`cleanup-/tmp`、`trash-utab`、`zswap-zstd` 的逻辑搬到 Guile 脚本，`start` 为 `guile --no-auto-compile <script> …`。D1 没有原进程与 argv，按扫描报告记录“原实现无进程”。
- **D2**（原 lambda 调外部程序）：`lock-root-password` 的 `passwd` 路径、`user-password` 的用户名与 `chpasswd` 路径提成 argv；`zero?` 与恒真语义落在脚本退出码。
- **ppd-profile-init**：`switch-script` 按裁决 6 仍由 `hardware.scm` 的 `program-file` 拼装，包装只做两件事：把 `PPDCTL`、`PPD_AC_SUPPLY_NAME` 放进环境，然后 `execl` 外置脚本并透传原参数；udev 的 `RUN+=` 消费点与参数（`on`/`off`）未动。
- `stop` 保持 `#~(const #f)`：这六个都是 `one-shot? #t` 服务，原 stop 就是 const #f；改成 `make-kill-destructor` 会在没有进程时引入无意义行为。

## 2. start 对照表

| 服务 | 变换前 start（生成物摘要） | 变换后 start（生成物摘要） |
| --- | --- | --- |
| `cleanup-/tmp` | `(lambda () (use-modules (guix build utils)) … (invoke <find> "/tmp" …) … #t)` | `(make-forkexec-constructor (list <guile> "--no-auto-compile" <cleanup-tmp> <find>) #:environment-variables (environ) #:log-file "…/cleanup-tmp.log")` |
| `trash-utab` | `(lambda () (let ((home-prefix (string-append "/home/" "brokenshine")) …) … #t))` | `(make-forkexec-constructor (list <guile> "--no-auto-compile" <trash-utab> "brokenshine") #:environment-variables (environ) #:log-file "…/trash-utab.log")` |
| `ppd-profile-init` | `(lambda _ (zero? (system* <switch-script> "init")))` | `(make-forkexec-constructor (list <switch-script> "init") #:environment-variables (environ) #:log-file "…/ppd-profile-init.log")` |
| `zswap-zstd` | `(lambda _ (use-modules (ice-9 textual-ports) (srfi srfi-13)) … #t)` | `(make-forkexec-constructor (list <guile> "--no-auto-compile" <zswap-zstd>) #:environment-variables (environ) #:log-file "…/zswap-zstd.log")` |
| `lock-root-password` | `(lambda _ (unless (zero? (system* <passwd> "--lock" "root")) (format …)) #t)` | `(make-forkexec-constructor (list <guile> "--no-auto-compile" <lock-root-password> <passwd>) #:environment-variables (environ) #:log-file "…/lock-root-password.log")` |
| `user-password` | `(lambda _ (zero? (system* <user-password-apply>)))` | `(make-forkexec-constructor (list <guile> "--no-auto-compile" <user-password-apply> "brokenshine" <chpasswd>) #:environment-variables (environ) #:log-file "…/user-password.log")` |

`ppd-profile-init` 的 `<switch-script>` 本身也变了：从内嵌 logic 的 program-file 变成薄包装，内容为 `setenv PPDCTL`、`setenv PPD_AC_SUPPLY_NAME`、`execl guile --no-auto-compile files/scripts/ppd-profile-switch (cdr (command-line))`。udev 规则仍引用该包装的 store 路径并传 `on`/`off`。

## 3. 脚本内容与退出语义

`files/scripts/` 的六个脚本都是纯 Guile（无 shebang，靠 argv 里的 guile 执行），逻辑与原内嵌代码相同；差异只来自把构建期插值搬到 argv/env，以及去掉 `(guix build utils)`：

| 服务 | 外置差异（行为不变） |
| --- | --- |
| `cleanup-tmp` | `invoke <find>` 改 `system* find-bin`（find 路径走 argv）；删除 `(use-modules (guix build utils))`；末尾 `#t` 改 `(exit 0)` |
| `trash-utab` | `#$username` 改 argv；本地 `mkdir-p` 替代 build-utils 的同名函数；其余 S 表达式逐字保留；`#t` 改 `(exit 0)` |
| `ppd-profile-switch` | `#$ppdctl` 改 `(getenv "PPDCTL")`；`machine-ref 'ac-supply-name` 改 `(getenv "PPD_AC_SUPPLY_NAME")`；其余逐字保留 |
| `zswap-zstd` | `use-modules` 移到脚本顶部；`#t` 改 `(exit 0)`；其余逐字保留 |
| `lock-root-password` | `passwd` 路径改 argv；`#t` 改 `(exit 0)`，保住“passwd 失败也返回成功”的恒真语义 |
| `user-password-apply` | `username` 与 `chpasswd` 路径改 argv；`hash-file` 用 `user` 变量；外层 `zero?` 去掉，脚本 `exit 0/1` 直接成为进程退出码 |

脚本 sha256：`cleanup-tmp` `9d4f4629…`、`trash-utab` `fb1ff870…`、`ppd-profile-switch` `41499984…`、`zswap-zstd` `20efc36a…`、`lock-root-password` `2a18f31b…`、`user-password-apply` `72f049a7…`。

## 4. 生成物与回归

| 检查 | 结果 |
| --- | --- |
| 六份 `shepherd-<名>.scm` 的 `#:start` 之后内容 | 与变换前逐字相同（`tail_identical=True`），即 provision/requirement/documentation/one-shot?/respawn?/stop/actions 不变 |
| `trash-utab`、`zswap-zstd` 的 use-modules 前缀 | 只少了原 `(modules …)` 注入的 `(ice-9 rdelim)` / `(ice-9 textual-ports) (srfi srfi-13)`，脚本自己 import |
| system shepherd.conf | 98 个服务文件，92 个路径不变，6 个是本批次服务的新路径；`guix-home-brokenshine` 与 smartd 均不变 |
| `shepherd-smartd.scm` | 仍是 `w6yfxiarc…`，sha256 `32f8ea4e…`，与基线逐字节相同 |
| system drv | 10 个 `.drv` 输入中 7 个不变；变化的 `etc.drv`（只有 ppd udev 规则文件不同）、`boot.drv`（只差 shepherd.conf 与 activate.scm 路径）、`activate.scm.drv`（只差一个 activation-service 路径，即 udev 规则） |
| home drv | 仍为 `q1pjzakvyc8npdxzimmkzi5xaj6wnbwx-home.drv`（本批次只动 system 文件） |

## 5. 踩到的坑

1. **D1 没有 argv 基线**：`cleanup-/tmp`、`trash-utab`、`zswap-zstd` 原来在 shepherd 进程内执行，没有 argv；条件 3 只能按文件系统效果、退出码与“原实现无进程”记录。`cleanup-/tmp` 的日志路径用 `cleanup-tmp.log`（服务名里的 `/` 不能进文件名）。
2. **脚本不是逐字节相同**：D1/D2 的构建期插值必须搬到 argv/env，且 `(guix build utils)` 在运行时不可用，因此脚本多了 argv 绑定和本地 `mkdir-p`、`invoke` 改成 `system*`。上表列出全部差异；其余逻辑逐字保留。
3. **one-shot 的 stop**：六个服务都是 `one-shot? #t`，保留 `stop #~(const #f)`。S4 的“stop 只剩 make-kill-destructor”对一次性服务不适用，硬改会在没有进程时调用 kill。
4. **ppd 的共享脚本**：`switch-script` 仍由 `program-file` 拼装，但只做环境注入与 `execl`；udev 的 `RUN+` 路径和 `on`/`off` 参数没变。外置脚本通过 `PPDCTL` 与 `PPD_AC_SUPPLY_NAME` 拿到构建期值，不再把 `machine-ref` 带进运行时。
5. **系统服务环境**：system shepherd 默认环境只有 `PATH`，而原 lambda 里的 `system*` 继承 shepherd 进程环境；本次统一保留 `#:environment-variables (environ)`，与批次一裁决 A 一致。
6. **验证命令**：`system build config.scm` 可直接跑；home 仍受批次一记录的 `home.scm` 独立入口缺口影响，本次只需确认 home drv 未变。

## 6. 复现命令

```sh
# system 构建
/gnu/store/c6ha2q0cyd0jk4xqpkxqczbikhfs4prp-guix-command \
  time-machine -C source/channel.lock -- system build config.scm

# 生成物：<system>/boot 指向的 shepherd.conf 里有全部 shepherd-<名>.scm 路径。
# home 侧确认 drv 未变：
/gnu/store/c6ha2q0cyd0jk4xqpkxqczbikhfs4prp-guix-command \
  time-machine -C source/channel.lock -- home build \
  -e '(begin (use-modules (gnu system) (gnu services) (gnu system shadow)) (load "config.scm") %home)' -d
```
