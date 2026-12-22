# G4 批次三验证报告：剩余 shepherd 服务与脚本资产

- 仓库分支：`migration/pure-scheme`
- 基线（批次二系统构建）：`xjj8lipgibzyg0dfz4wy1a48ji3i3ij6-system.drv`（store `35h0whbs…`）；home 基线 `q1pjzakvyc8npdxzimmkzi5xaj6wnbwx-home.drv`（store `cjax5p7y…`）
- 变换后：system `n78mfpiq8jywj8y3jnb6ys500005shl1-system.drv`（store `8nibddr3…`）；home `4yk0wy4a2v562ds6xrwr8knylwn95ldf-home.drv`（store `v5hs3pr3…`）
- 日期：2026-12-05

## 0. 实际范围与任务清单的偏差

按仓库现场重新扫描，批次三实际处理：

- `lib/home/services.scm`：winapps-watchdog、flatpak-profile-install、adhoc-services、cpu-dma-latency、ac-cpu-dma-policy、logind-lock-bridge（这 6 个是 L 类；winapps 与 ac 实际在 home/services，不在任务写的 system/services 或 hardware）。
- `lib/home/services.scm` 的两个 shepherd-timer 脚本：flatpak-user-update、kb-backup（kb-backup 在任务清单里；auto-update 目录下另一个同类脚本一并对齐，避免 G4 留内嵌脚本）。
- `lib/system/networking.scm`：nftables-reconciler、mihomo-daemon（D0+S 模板脚本）。
- `lib/system/services.scm`：beesd（内嵌 program-file 的最后一项）。
- 不再处理：`lock-root-password`、user-password、cleanup-/tmp、trash-utab、ppd-profile-init、zswap-zstd 已在批次二完成；smartd 已是目标形状。
- 任务提到的 `hibernate 相关` 与 `udev-startup` 在当前 `lib/` 没有对应 shepherd-service：hibernate 只有 polkit 规则，udev 共享脚本只有已处理的 switch-script（批次二）。`winapps-watchdog` 实际在 home，不在 system；`cpu-dma` 是 Guile 脚本，不是 C 程序；`logind-lock-bridge` 是 `.scm`，不是 `.sh`；flatpak 是 Guile，不是 shell。按现场为准执行。

## 1. start 对照表

### lib/home/services.scm

| 服务 | 变换前 start（生成物） | 变换后 start（生成物） |
| --- | --- | --- |
| `winapps-watchdog` | `(lambda args ((make-forkexec-constructor (list <guile> "--no-auto-compile" <dotfiles/.../winapps-watchdog>) #:environment-variables (environ) #:log-file <计算式>) args))` | `(make-forkexec-constructor (list <guile> "--no-auto-compile" <dotfiles/.../winapps-watchdog>) #:environment-variables (environ) #:log-file "…/winapps-watchdog.log")` |
| `flatpak-profile-install` | `(lambda args ((make-forkexec-constructor (list <program-file>) #:environment-variables (environ) #:log-file <计算式>) args))` | `(make-forkexec-constructor (list <guile> "--no-auto-compile" <files/scripts/flatpak-profile-install> <flatpak> <apps.list>) #:environment-variables (environ) #:log-file "…/flatpak-profile-install.log")` |
| `adhoc-services` | `(lambda args ((make-forkexec-constructor (list <guile> "--no-auto-compile" <dotfiles/.../adhoc-services> "reload") #:environment-variables (environ) #:log-file <计算式>) args))` | `(make-forkexec-constructor (list <guile> "--no-auto-compile" <dotfiles/.../adhoc-services> "reload") #:environment-variables (environ) #:log-file "…/adhoc-services.log")` |
| `cpu-dma-latency` | `(lambda args ((make-forkexec-constructor (list <program-file>) #:environment-variables (environ) #:log-file <计算式>) args))` | `(make-forkexec-constructor (list <guile> "--no-auto-compile" <files/scripts/cpu-dma-latency>) #:environment-variables (environ) #:log-file "…/cpu-dma-latency.log")` |
| `ac-cpu-dma-policy` | `(lambda args ((make-forkexec-constructor (list <program-file>) #:environment-variables (environ) #:log-file <计算式>) args))` | `(make-forkexec-constructor (list <guile> "--no-auto-compile" <files/scripts/ac-cpu-dma-policy> <herd>) #:environment-variables (environ) #:log-file "…/ac-cpu-dma-policy.log")` |
| `logind-lock-bridge` | `(lambda args ((make-forkexec-constructor (list <guile> "--no-auto-compile" <local-file tmp/logind-lock-bridge.scm>) #:environment-variables (environ) #:log-file <计算式>) args))` | `(make-forkexec-constructor (list <guile> "--no-auto-compile" <files/scripts/logind-lock-bridge.scm>) #:environment-variables (environ) #:log-file "…/logind-lock-bridge.log")` |

winapps、adhoc、logind 的脚本 store 路径前后相同（内容寻址）；logind 的文件从 `tmp/` 移到 `files/scripts/`，内容逐字节不变。

### shepherd-timer

| 定时器 | 变换前 command | 变换后 command |
| --- | --- | --- |
| `flatpak-user-update` | `<program-file flatpak-user-update>` | `<guile> "--no-auto-compile" <files/scripts/flatpak-user-update> <flatpak>` |
| `kb-backup` | `<program-file kb-backup>` | `<guile> "--no-auto-compile" <files/scripts/kb-backup> <git>` |

### lib/system/networking.scm

两个服务的 `start` 形状本来就是直接构造函数，变的是脚本变量的拼装：

| 服务 | 变换前 | 变换后 |
| --- | --- | --- |
| `nftables-reconciler` | `render-script` 用 sed 把 `@GUILE_BIN@`/`@MKDIR_BIN@`/`@NFT_BIN@` 写进 `tmp/nftables-reconcile` 的 computed-file | `program-file` 薄包装：`setenv NFT_BIN`、`setenv MKDIR_BIN`，`execl guile --no-auto-compile files/scripts/nftables-reconcile` |
| `mihomo-daemon` | 同上，`tmp/mihomo-run` + 6 处替换（age、mihomo、模板、密文） | 薄包装：`setenv AGE_BIN/AGE_IDENTITY/MIHOMO_BIN/MIHOMO_TEMPLATE/SUBS_CIPHER/MKDIR_BIN`，再 execl 外置脚本 |

包装生成物里每个环境变量的值与旧脚本里被 sed 展开的路径逐元素相同：

| 变量 | 旧脚本（展开后） | 新包装 |
| --- | --- | --- |
| `NFT_BIN` | `…-nftables-1.0.8/sbin/nft` | 同 |
| `MKDIR_BIN` | `…-coreutils-9.1/bin/mkdir` | 同 |
| `AGE_BIN` | `…-age-1.3.2/bin/age` | 同 |
| `AGE_IDENTITY` | `/home/brokenshine/.local/share/keys/age` | 同 |
| `MIHOMO_BIN` | `…-mihomo-1.19.33/bin/mihomo` | 同 |
| `MIHOMO_TEMPLATE` | `/home/brokenshine/.config/mihomo/config.yaml` | 同 |
| `SUBS_CIPHER` | `…-mihomo-subscriptions.age` | 同 |

两个 start 仍保持 `(list <wrapper>)` 单元素、日志仍为 `/var/log/{nftables-reconciler,mihomo}.log`，没有 `#:environment-variables`（保持原来系统默认 PATH），argv 无变化。

### lib/system/services.scm

| 服务 | 变换前 | 变换后 |
| --- | --- | --- |
| `beesd` | `(make-forkexec-constructor (list <program-file beesd-run>) #:log-file "/var/log/beesd.log")` | `(make-forkexec-constructor (list <guile> "--no-auto-compile" <files/scripts/beesd-run> <uuid> <mapper> <util-linux/sbin> <beesd>) #:log-file "/var/log/beesd.log")` |

`beesd` 不再依赖 program-file 的 `(guix build utils)` 预置；脚本自带本地 `mkdir-p`。

## 2. 脚本与逻辑差异

| 服务 | 外置文件 | 差异（行为不变） |
| --- | --- | --- |
| winapps-watchdog | 保留 `dotfiles/immutable/.../winapps-watchdog` | 只拆 lambda、日志字面化；脚本未移动（属于 dotfiles 包资产） |
| flatpak-profile-install | `files/scripts/flatpak-profile-install` | `#$flatpak` 与 apps.list 改 argv；`(exit 0/1)` 不变 |
| adhoc-services | 保留 `dotfiles/mutable/.../adhoc-services` | 只拆 lambda、日志字面化；`reload` 参数不变 |
| cpu-dma-latency | `files/scripts/cpu-dma-latency` | 原 program-file 体原样搬到文件；无插值 |
| ac-cpu-dma-policy | `files/scripts/ac-cpu-dma-policy` | `#$herd` 改 argv；轮询与 sleep 语义原样 |
| logind-lock-bridge | `files/scripts/logind-lock-bridge.scm` | 原 `tmp/` 文件逐字节复制；无插值 |
| flatpak-user-update | `files/scripts/flatpak-user-update` | flatpak 路径改 argv；电源判断与退出码原样 |
| kb-backup | `files/scripts/kb-backup` | git 路径改 argv；`(guix build utils)` 的 `mkdir-p` 改本地实现；其余逻辑原样；退出码恒 0 |
| nftables-reconcile | `files/scripts/nftables-reconcile` | 去掉 sed 占位符，`nft`/`mkdir` 改读 `NFT_BIN`/`MKDIR_BIN`；其余逻辑原样 |
| mihomo-run | `files/scripts/mihomo-run` | 去掉 sed 占位符；`env-or` 仍保留，包装负责注入；其余逻辑原样 |
| beesd-run | `files/scripts/beesd-run` | uuid/mapper/util-sbin/beesd 改 argv；`mkdir-p` 本地实现；symlink+execl 逻辑原样 |

## 3. 验证结果

| 检查 | 结果 |
| --- | --- |
| home build | 成功；`q1pjzakvy…-home.drv` → `4yk0wy4a…-home.drv`，store `cjax5p7y…` → `v5hs3pr3…` |
| system build | 成功；`xjj8lipg…-system.drv` → `n78mfpiq…-system.drv`，store `35h0whbs…` → `8nibddr3…` |
| home shepherd.conf | 31 个服务文件：8 个变化（6 个本批次服务 + 2 个定时器），23 个路径不变 |
| system shepherd.conf | 98 个服务文件：4 个变化（nftables-reconciler、mihomo-daemon、beesd、guix-home 入口），94 个路径不变 |
| smartd | `shepherd-smartd.scm` 未变，sha256 `32f8ea4e…` |
| 每份变更服务文件的 `#:start` 之后内容 | 与变换前逐字相同（provision/requirement/documentation/one-shot?/respawn?/stop/actions 不变）；定时器的 command 除外 |
| system drv 输入 | 10 个 `.drv` 输入中只有 `boot.drv` 变化；boot 内容把 shepherd.conf 与 activate.scm 路径归一化后逐字节相同；`etc` 无变化 |
| 旧 `tmp/` 资产 | `tmp/{nftables-reconcile,mihomo-run,logind-lock-bridge.scm}` 已删除（gitignored，不进入提交） |

## 4. G4 清零与剩余

- 所有 `lib/` 下的 `(shepherd-service …)`：`start` 只剩 `make-forkexec-constructor` 或 dbus 的 `const #t`；没有 `start #~(lambda …)`，没有 `#$#~` 双 gexp，没有 `#:log-file #$…` 动态日志，没有 `(modules …)` / `with-imported-modules`。
- 剩余 `program-file`：networking 两个薄包装与 hardware 的 `switch-script`，都是裁决 6 允许的“引用拼装”，脚本实体已外置。
- `winapps-watchdog` 与 `adhoc-services` 的脚本仍住在 dotfiles 包内，不迁入 `files/scripts/`；裁决与依据见 §4.1。
- 非 shepherd 遗留：`lib/system/networking.scm` 的 NM dispatcher 仍用 `render-script`（`tmp/nm-dispatcher-trusted-connection`），不在 G4 shepherd 范围；评估见 §4.2。`lib/system/services.scm` 的 fstrim/guix-gc 是直接命令的 shepherd-timer，无内嵌脚本。

### 4.1 dotfiles 脚本资产：不迁

两个服务都用 `local-file` 指向 dotfiles 包内的源文件，而不是 `~/.local/bin` 的部署路径：

- `winapps-watchdog`：`lib/home/services.scm` 引用 `../../dotfiles/immutable/utilities/.local/bin/winapps-watchdog`。该文件属于 `dotfiles/immutable/utilities` 包，`lib/home/dotfiles.scm` 的 `home-dotfiles-service-type` 把 `directories '("../../dotfiles/immutable")` 的 `utilities` 包复制到 store 后经 stow 布局链到 `~/.local/bin/winapps-watchdog`。也就是说，仓库源既是 stow 包的输入，也是 shepherd 的 hermetic 输入；把它搬到 `files/scripts/` 会让 stow 包少一个已部署资产，或在两处重复维护同一脚本。`dotfiles/immutable/utilities/AGENTS.md` 也把该路径登记为“由 Home Shepherd 直接启动”的包资产。
- `adhoc-services`：引用 `../../dotfiles/mutable/tools/adhoc-services/.local/bin/adhoc-services`。该目录有 `.stow-package`，`guix-center mutable-stow deploy` 把同一文件直链到 `~/.local/bin/adhoc-services`，`dotfiles/mutable/AGENTS.md` 把它登记为用户 CLI（`~/.local/bin/adhoc-services`）。服务与 CLI 共用这一个入口；搬到 `files/scripts/` 会把用户命令从 `~/.local/bin` 移除，或留下两份脚本。

因此两者是 dotfiles 包资产而非配置实体；迁移必须同时改 dotfiles 包（排除/软链该资产，并调整 `source/config.org` 的部署声明），超出本卡允许的改动面。G4 的脚本清零在“配置仓库自有的脚本”范围内完成，这两个 `local-file` 引用保留：服务仍从仓库源拿到确定字节，不依赖 `$HOME` 的部署状态。若以后要把它们纳入 `files/scripts/`，应先由 dotfiles 侧决定资产归属（保留 stow 部署则不应复制；取消部署则把唯一资产移入 `files/scripts/` 并更新 stow 包），再改服务引用。

### 4.2 NM dispatcher 的 render-script：评估

`dispatcher-script`（`lib/system/networking.scm`）不是 shepherd 脚本：它由 `activation-service-type` 复制到 `/etc/NetworkManager/dispatcher.d/10-trusted-ssid`，由 NetworkManager 按 dispatcher 机制调用，接收 NM 提供的固定环境与事件参数，并以退出码表达成功/失败。当前 `render-script` 用 `computed-file` 把 `@GUILE_BIN@`、`@AGE_BIN@`、`@AGE_IDENTITY@`、`@MKDIR_BIN@`、`@NFT_BIN@` 与加密订阅路径在构建期替换进模板，产物带 shebang 和可执行位，正好满足 NM 对 dispatcher 文件的要求。

`files/scripts/` 的普通文件不是可执行 store 文件：directories 里的 `local-file` 只有内容，没有可执行位和 shebang 生成；直接搬过去会让 activation 复制出一个不可执行的 dispatcher。可行做法只能是保留一个 `program-file`/`computed-file` 薄包装（setenv 后 execl 外置脚本），本质上和 networking 的 nftables/mihomo 包装相同，但收益只是把 sed 替换改成环境变量，且 NM 的调用环境、参数与退出语义都要额外验证。因此本次不动；若后续做通用的 activation/udev/NM 脚本资产迁移，再按“外置脚本 + 可执行包装”统一处理。
- 任务提到的 `hibernate` 与 `udev-startup` 在 shepherd 集合中不存在，已在 §0 说明。

## 5. 踩到的坑

1. 共享工作树里同时有其他 worker 的改动（G5 机器数据、散文迁移等），本次只提交自己的三个源文件和脚本；验证按“变更服务文件 vs 未变服务文件”隔离，home 31 与 system 98 的未变项已逐路径核对。
2. `tmp/` 被 gitignore，`git mv` 不可用；nftables/mihomo/logind 的脚本都是复制到 `files/scripts/` 后删除 tmp 残骸。
3. 两个定时器原命令是单元素 program-file；改成 `guile --no-auto-compile script <依赖路径>` 后，参数逐元素包含原 program-file 内的构建期路径（flatpak、git），定时器没有 log-file 字段。
4. `beesd` 的 program-file 原本依赖 `(guix build utils)` 的 `mkdir-p`，外置用本地实现；`spec->pkg` 保留在配置层作为 argv 传入。
5. nftables/mihomo 的旧脚本用 `env-or` 允许环境覆盖；新包装先 `setenv` 再 execl，脚本内的环境读取路径不变，环境变量值已逐项核对。

## 6. 当前核对命令

历史 derivation 哈希、服务计数与 mihomo 条目不再对应当前源码。当前用下面的命令生成配置，再从 shepherd.conf 列出的服务文件中核对 provision、requirement、start 与参数。

```sh
/gnu/store/c6ha2q0cyd0jk4xqpkxqczbikhfs4prp-guix-command \
  time-machine -C channel.lock -- system build config.scm -d
/gnu/store/c6ha2q0cyd0jk4xqpkxqczbikhfs4prp-guix-command \
  time-machine -C channel.lock -- home build home.scm
```
