# Shepherd 服务历史扫描记录

- 扫描对象：`Guix-configs` 仓库 `lib/` 下全部 `(shepherd-service …)` 块
- 仓库分支：`migration/pure-scheme`，扫描时 HEAD `4b76e3b0`
- 日期：2026-12-04
- 范围：只读扫描。本文件是 G4 变换规则的输入，不是变换本身。
- 依据：`guix-center/docs/tasks/G4-shepherd-standardization.md` T1；目标形状见 `STRUCTURE.md` §S4。

## 0. 当前核对方法

以 lib/ 源码和 Home/System 构建产物为准；下列历史分类与计数只描述当时的扫描对象，不代表当前服务集合。

`grep -rn "(shepherd-service" lib/` 得到 22 个块（`grep shepherd-service` 的 31 处里另 9 处是 `shepherd-service-type` 等类型引用）。用保留位置的括号扫描（跳过字符串、`;` 注释、`#| |#`）逐个切出完整块，核对 provision、start、`#:log-file`、`#$#~` 与程序来源。

发现的两个与卡面口径有关的事实，先写在前面：

1. **卡面写的 `#0~` 在仓库里不存在**。实际技巧写作 `#$#~`（外层 `#$` 把一个 gexp 作为值嵌进 start 的 gexp），共 22 次，分布在 11 个块；每个块各两次：`#:environment-variables #$#~(environ)` 与 `#:log-file #$#~(string-append …)`。
2. **卡面的三类不是互斥的一维分类**。当前树里，“第一参数是脚本引用 / 第一参数是 file-append 列表”说的是程序来源，“完全内嵌 lambda”说的是 start 形状。11 个块还额外套了一层机械包装 `#~(lambda args ((make-forkexec-constructor …) args))`，拆掉包装后才是卡面要分的三类。报告因此按**两个轴**列：start 形状与程序来源，末尾给出卡面三类的归并统计。

## 1. 分类口径

### 1.1 start 形状（按书写形态）

| 代号 | 形状 | 说明 |
| --- | --- | --- |
| **D0** | 直接 forkexec | `start` 直接是 `#~(make-forkexec-constructor …)` |
| **L** | lambda 包装 forkexec | `start` 是 `#~(lambda args ((make-forkexec-constructor …) args))`；lambda 体内除构造函数与 `args` 外无逻辑 |
| **D1** | 内嵌 lambda（Guile 逻辑） | `start` 是 `(with-imported-modules … #~(lambda () …))` 或 `#~(lambda _ …)`，体内是实际程序逻辑 |
| **D2** | 内嵌 lambda（调外部程序） | lambda 体内只有 `system*`/`invoke` 等一两步调用，没有 forkexec 构造函数 |
| **D3** | 占位 | `start` 是 `#~(const #t)`，没有进程 |

### 1.2 程序来源（forkexec 第一参数或 lambda 内的程序）

| 代号 | 来源 |
| --- | --- |
| **S** | 脚本引用：`(list #$@(list <script-gexp>))`，script 是 `program-file`、`computed-file` 或 `local-file` 脚本路径 |
| **F** | file-append 列表：第一元素是 `(file-append <package> "/bin/…")`，后跟参数 |
| **E** | 内嵌 `program-file`：脚本体直接写在服务定义里（可能同时属于 S，因为第一参数是 program-file 的值） |
| **N** | 没有 forkexec：逻辑在 lambda 内，或 `const` 占位 |

`E` 与 `S` 会重叠：`beesd`、`cpu-dma-latency`、`ac-cpu-dma-policy`、`flatpak-profile-install`、`user-password` 的脚本都是内嵌 `program-file`，同时以脚本引用形式进入 argv。下文“程序来源”列写 `S/E` 这种组合。

## 2. 逐服务清单

22 个块，按文件与行号排列。“双 gexp”指该块是否使用 `#$#~`（环境变量或日志，至少一处）。

| # | 文件:行 | provision | start 形状 | 程序来源 | 卡面类 | 双 gexp | log-file |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | `lib/home/desktop.scm:27` | `dbus` | D3 | N | 其他 | 无 | 无 |
| 2 | `lib/home/desktop.scm:61` | `oo7-daemon` | L | F: `oo7/libexec/oo7-daemon` | file-append 列表 | 有 | 动态 |
| 3 | `lib/home/desktop.scm:81` | `kdeconnect` | L | F: `kdeconnect/bin/kdeconnect-indicator` | file-append 列表 | 有 | 动态 |
| 4 | `lib/home/desktop.scm:101` | `mpris-proxy` | L | F: `bluez/bin/mpris-proxy` | file-append 列表 | 有 | 动态 |
| 5 | `lib/home/desktop.scm:121` | `poweralertd` | L | F: `poweralertd/bin/poweralertd` + `-s` | file-append 列表 | 有 | 动态 |
| 6 | `lib/home/desktop.scm:142` | `clipsync` | L | S: `guile --no-auto-compile` + `local-file tmp/clipsync.scm` | 脚本引用 | 有 | 动态 |
| 7 | `lib/home/services.scm:22` | `winapps-watchdog` | L | S: `guile --no-auto-compile` + `local-file dotfiles/immutable/.../winapps-watchdog` | 脚本引用 | 有 | 动态 |
| 8 | `lib/home/services.scm:100` | `flatpak-profile-install` | L | S/E: `program-file "flatpak-profile-install"`（45-96 行） | 脚本引用 | 有 | 动态 |
| 9 | `lib/home/services.scm:119` | `adhoc-services` | L | S: `guile --no-auto-compile` + `local-file dotfiles/mutable/.../adhoc-services` + `reload` | 脚本引用 | 有 | 动态 |
| 10 | `lib/home/services.scm:142` | `cpu-dma-latency` | L | S/E: `program-file "cpu-dma-latency"` | 脚本引用 | 有 | 动态 |
| 11 | `lib/home/services.scm:170` | `ac-cpu-dma-policy` | L | S/E: `program-file "ac-cpu-dma-policy"` | 脚本引用 | 有 | 动态 |
| 12 | `lib/home/services.scm:233` | `logind-lock-bridge` | L | S: `guile --no-auto-compile` + `local-file tmp/logind-lock-bridge.scm` | 脚本引用 | 有 | 动态 |
| 13 | `lib/system/fs-services.scm:14` | `cleanup-/tmp` | D1 | N | 内嵌 lambda | 无 | 无 |
| 14 | `lib/system/fs-services.scm:42` | `trash-utab` | D1 | N | 内嵌 lambda | 无 | 无 |
| 15 | `lib/system/hardware.scm:145` | `ppd-profile-init` | D2 | N（`system*` 调 `switch-script`） | 内嵌 lambda | 无 | 无 |
| 16 | `lib/system/hardware.scm:193` | `zswap-zstd` | D1 | N | 内嵌 lambda | 无 | 无 |
| 17 | `lib/system/networking.scm:89` | `nftables-reconciler` | D0 | S: `nft-reconcile-script`（`render-script` 生成） | 脚本引用 | 无 | 字面量 `/var/log/nftables-reconciler.log` |
| 18 | `lib/system/networking.scm:102` | `mihomo-daemon` | D0 | S: `mihomo-run-script`（`render-script` 生成） | 脚本引用 | 无 | 字面量 `/var/log/mihomo.log` |
| 19 | `lib/system/services.scm:84` | `lock-root-password` | D2 | N（`system*` 调 `shadow/bin/passwd`） | 内嵌 lambda | 无 | 无 |
| 20 | `lib/system/services.scm:103` | `user-password` | D2 | N（`system*` 调 `program-file "user-password-apply"`） | 内嵌 lambda | 无 | 无 |
| 21 | `lib/system/services.scm:116` | `beesd` | D0 | S/E: `program-file "beesd-run"` | 脚本引用 | 无 | 字面量 `/var/log/beesd.log` |
| 22 | `lib/system/services.scm:174` | `smartd` | D0 | F: `smartmontools/sbin/smartd` + `-n` | file-append 列表 | 无 | 字面量 `/var/log/smartd.log` |

卡面类按**拆掉 L 包装后**的 forkexec 第一参数归类：L 只是同一 argv 的延时求值包装，不单独成类。22 个服务落到卡面四类：**脚本引用 10、file-append 列表 5、内嵌 lambda 6、其他 1**。

## 3. 逐服务外置难点

### lib/home/desktop.scm

- **27 `dbus`**：`start #~(const #t)`、`stop #~(const #f)`，没有进程也没有脚本。G4 规则应把它列为“无程序的服务”例外，不能为统一形状凭空造脚本。
- **61 `oo7-daemon`**：L 包装，程序是 file-append 二进制。外置只需拆掉 lambda 包装；难在 `#:environment-variables #$#~(environ)`：目标形状没有环境变量字段，而 `oo7-daemon` 需要会话总线环境（`DBUS_SESSION_BUS_ADDRESS` 等）。要么保留 lambda 包装，要么在契约里定“显式环境变量白名单”，否则条件 3 无法证明。日志要从 `XDG_STATE_HOME/HOME` 计算公式改成 `/home/brokenshine/.local/state/shepherd/oo7-daemon.log`。
- **81 `kdeconnect`**：同 `oo7-daemon`，另注意 `auto-start? #f`，行为等价验证要显式启动一次。
- **101 `mpris-proxy`**：同 `oo7-daemon`，file-append `bluez/bin/mpris-proxy`。
- **121 `poweralertd`**：同 `oo7-daemon`，argv 多一个 `-s`。
- **142 `clipsync`**：脚本在 `tmp/clipsync.scm`（tangle 产物），没有 shebang，靠 `guile --no-auto-compile` 运行；目标要移到 `files/scripts/clipsync.scm`。argv 结构可以保持不变（`guile --no-auto-compile <script>`），只有脚本 store 路径变；双 gexp 与日志同前。

### lib/home/services.scm

- **22 `winapps-watchdog`**：脚本已经在 `dotfiles/immutable/utilities/.local/bin/winapps-watchdog`，不是仓库 `files/scripts/`。外置要把脚本收进 `files/scripts/`，否则 G4 的“脚本资产是仓库内可编辑实体”落不了地；双 gexp 与日志同前。
- **100 `flatpak-profile-install`**：脚本是内嵌 `program-file`（45-96 行，约 50 行），体内有 `#$flatpak` 与 `#$apps-file`（`local-file source/files/flatpak/apps.list`）两处构建期插值。外置到 `files/scripts/` 后，这两处要么改为 argv/环境变量传路径，要么保留 `program-file` 包装；前者会改启动命令行，后者不符合“start 只剩 make-forkexec-constructor”的写法，需要裁决。该服务是 `one-shot? #t`，退出码 0/1 语义要原样保留。
- **119 `adhoc-services`**：脚本在 `dotfiles/mutable/...`，当前 argv 是 `guile --no-auto-compile <script> reload`。收进 `files/scripts/` 后 argv 可保持同形；注意 `dotfiles/mutable` 是 Stow 直链（保存即生效），移动会改变“改脚本即生效”的既有工作流，需在规则里写明。
- **142 `cpu-dma-latency`**：内嵌 `program-file`（9 行），没有插值；现在以单元素 argv `(<store>/cpu-dma-latency)` 运行，`program-file` 自带 shebang。改成 `guile --no-auto-compile files/scripts/cpu-dma-latency` 后 argv[0] 从脚本变 guile，这是条件 3 的判定口径问题；若要保住 argv，需保留 `program-file` 或引入可执行 local-file 的方案。
- **170 `ac-cpu-dma-policy`**：内嵌 `program-file`（约 45 行），体内有 `#$herd`（`file-append shepherd "/bin/herd"`）构建期插值，并用 `system* herd start/stop cpu-dma-latency`。外置后 herd 路径要么写死 store 路径（不易维护），要么作为 argv/环境变量传入；其余轮询逻辑原样搬。
- **233 `logind-lock-bridge`**：脚本在 `tmp/logind-lock-bridge.scm`（tangle 产物），没有 shebang，argv 是 `guile --no-auto-compile <script>`；目标移 `files/scripts/`，双 gexp 与日志同前。

### lib/system/fs-services.scm

- **14 `cleanup-/tmp`**：D1，`start` 是 `(with-imported-modules (source-module-closure '((guix build utils))) #~(lambda () …))`，体内用 `invoke findutils find`、`chmod`、写 `/run/cleanup-tmp-done` 标记。当前没有独立进程，因此没有 argv 可比；外置成脚本等于新增一个子进程。G4 必须先定义“原 start 是进程内 lambda”时的条件 3 口径（按文件系统效果与退出码比对）。`with-imported-modules` 与 `(modules %default-modules)` 在外置后消失，脚本需要自己 `use-modules` 或纯 shell/Guile 核心。
- **42 `trash-utab`**：D1，约 45 行 Guile：解析 `/proc/self/mountinfo`、写 `/run/mount/utab`，含 `#$username` 插值，`(modules (cons '(ice-9 rdelim) %default-modules))`。外置为 Guile 脚本；`username` 需要 argv/环境变量或构建期插值，`with-imported-modules` 的 build-utils 闭包可以缩掉。

### lib/system/hardware.scm

- **145 `ppd-profile-init`**：D2，lambda 只有 `(zero? (system* #$switch-script "init"))`。`switch-script` 是 `program-file`（`lib/system/hardware.scm:92`），同时被 `file->udev-rule` 的 `RUN+="<switch-script> on/off"` 引用。外置 `switch-script` 到 `files/scripts/` 时，udev 仍需要一个可执行的 store 文件，必须保留 `program-file` 包装或额外生成 wrapper；`ppd-profile-init` 的 start 可以改成直接 forkexec `(switch-script "init")`，但仍需先解掉 `#$switch-script` 的构建期引用。
- **193 `zswap-zstd`**：D1，`#~(lambda _ …)` 内联 Guile：读 `/proc/crypto`、写 `/sys/module/zswap/parameters/compressor`，`modules` 追加 `(ice-9 textual-ports)` 与 `(srfi srfi-13)`。外置为 Guile 脚本后 `modules` 字段可删，脚本自身 `use-modules`；无进程现状同样触发 D1 的 argv 口径问题。

### lib/system/networking.scm

- **89 `nftables-reconciler`**：D0，已是目标 start 形状，程序是 `render-script` 生成的 `computed-file`：模板 `tmp/nftables-reconcile` 用 `@GUILE_BIN@`/`@MKDIR_BIN@`/`@NFT_BIN@` 三处 sed 替换，脚本带 `#!/usr/bin/env -S <guile> --no-auto-compile` shebang，argv 是单元素脚本路径。外置难点：模板要从 `tmp/` 移到 `files/scripts/`，sed 替换要按 STRUCTURE 改成 gexp 插值；若改成 `guile script` argv，条件 3 的 argv[0]/长度变化需裁决。日志已是字面量，无需改。
- **102 `mihomo-daemon`**：同 `nftables-reconciler`，模板 `tmp/mihomo-run` 有 7 处替换，其中 `@AGE_IDENTITY@`、`@SUBS_CIPHER@`（`local-file` 加密订阅）与 age 密钥路径属于构建期输入。脚本外置后这些 `local-file` 依赖必须保留为脚本的构建期插值或 argv，不能丢；日志已字面量。

### lib/system/services.scm

- **84 `lock-root-password`**：D2，lambda 只做 `system* passwd --lock root`，失败时写 stderr，但函数总是返回 `#t`。外置成脚本时“失败也成功”的退出语义必须显式保留（否则 systemd/shepherd 的 one-shot 行为变化）；`modules %default-modules` 会消失。
- **103 `user-password`**：D2，lambda 只有 `(zero? (system* #$user-password-script))`；脚本本身是 `program-file "user-password-apply"`（`lib/system/services.scm:40` 起，约 55 行），体内有 `#$username` 与 `#$(file-append shadow "/sbin/chpasswd")` 插值，读 `/var/lib/accounts/<user>.password-hash` 后写 chpasswd。外置要把 program-file 体搬到 `files/scripts/user-password-apply`，插值改成 argv/环境变量或构建期替换；lambda 外层的 `zero?` 语义变成进程退出码。
- **116 `beesd`**：D0，已是目标 start 形状，程序是内嵌 `program-file "beesd-run"`（约 15 行）：symlink `/dev/disk/by-uuid/<uuid>` → `/dev/mapper/<mapper>`，设 `PATH` 后 `execl` beesd；体内有 `#$bees-uuid`、`#$%luks-mapper`、`#$(file-append util-linux "/sbin")`、`#$(file-append (spec->pkg "bees") "/sbin/beesd")`。外置难点：`spec->pkg` 是构建期包名解析，脚本里无法直接保留，需要构建期把解析后的 store 路径插值进脚本或作为 argv；日志已字面量。
- **174 `smartd`**：D0 + file-append 列表，已是目标形状，没有脚本逻辑。唯一构建期项是 `(spec->pkg "smartmontools")`；日志已字面量。这个服务可作为“无需变换、只做验证”的对照样本。

## 4. 统计

### 4.1 按 start 形状（书写形态）

| 形状 | 数量 | 服务 |
| --- | --- | --- |
| D0 直接 forkexec | 4 | nftables-reconciler、beesd、smartd |
| L lambda 包装 forkexec | 11 | home/desktop 的 oo7-daemon、kdeconnect、mpris-proxy、poweralertd、clipsync；home/services 的 winapps-watchdog、flatpak-profile-install、adhoc-services、cpu-dma-latency、ac-cpu-dma-policy、logind-lock-bridge |
| D1 内嵌 lambda（Guile 逻辑） | 3 | cleanup-/tmp、trash-utab、zswap-zstd |
| D2 内嵌 lambda（调外部程序） | 3 | ppd-profile-init、lock-root-password、user-password |
| D3 占位 const | 1 | dbus |

拆掉 11 个 L 包装后，直接 forkexec 变成 15 个（10 个脚本引用 + 5 个 file-append 列表），内嵌 lambda 6 个，占位 1 个。

### 4.2 按程序来源

| 来源 | 数量 | 服务 |
| --- | --- | --- |
| 脚本引用（S，含内嵌 program-file） | 10 | nftables-reconciler、mihomo-daemon、beesd、clipsync、winapps-watchdog、flatpak-profile-install、adhoc-services、cpu-dma-latency、ac-cpu-dma-policy、logind-lock-bridge |
| file-append 二进制列表（F） | 5 | oo7-daemon、kdeconnect、mpris-proxy、poweralertd、smartd |
| 进程内 lambda（N） | 6 | cleanup-/tmp、trash-utab、ppd-profile-init、zswap-zstd、lock-root-password、user-password |
| const 占位（N） | 1 | dbus |

### 4.3 双 gexp 与日志

| 项 | 数量 |
| --- | --- |
| 使用 `#$#~` 双 gexp 的块 | 11（全部是 L 类；22 次使用 = 11 次环境变量 + 11 次日志） |
| `#:log-file` 字面量 | 4（nftables-reconciler、mihomo-daemon、beesd、smartd） |
| `#:log-file` 动态计算 | 11（全部 L 类） |
| 没有 `#:log-file` | 7（dbus、cleanup-/tmp、trash-utab、ppd-profile-init、zswap-zstd、lock-root-password、user-password） |

### 4.4 文件分布

| 文件 | 块数 |
| --- | --- |
| `lib/home/desktop.scm` | 6 |
| `lib/home/services.scm` | 6 |
| `lib/system/networking.scm` | 2 |
| `lib/system/hardware.scm` | 2 |
| `lib/system/fs-services.scm` | 2 |
| `lib/system/services.scm` | 4 |
| 合计 | 22 |

## 5. 对 G4 变换规则的含义

### 5.1 按形状的规则

- **L 类（11 个，工作量最大）**：先做机械拆包，把 `#~(lambda args ((make-forkexec-constructor …) args))` 收敛成 `#~(make-forkexec-constructor …)`；随后按程序来源落到 S 或 F 规则。拆包本身不改变 argv（`args` 是空表），但去掉后 start 表达式的求值时机从“服务启动时”提前到“服务文件求值时”，需要确认 `#:environment-variables #$#~(environ)` 与动态日志的替代方案。**11 个 L 类全部需要处理双 gexp**，这是 G4 的核心风险集中区。
- **D0 + S（3 个：nftables-reconciler、mihomo-daemon、beesd）**：start 形状已达标。规则是“脚本资产化”：模板/内嵌 program-file 搬到 `files/scripts/`，`local-file`/gexp 只留引用；单元素 argv 的脚本若要保住 argv[0]，需要保留 program-file/computed-file 的可执行 store 文件，或接受 argv 口径变化。
- **D0 + F（1 个：smartd）**：已达标，只做验证，不做结构变换。
- **D1（3 个）**：没有独立进程。规则需要先回答“进程内 lambda 的 argv 是什么”。若转 forkexec 脚本，则出现新进程与新的 argv；条件 3 只能按“文件系统效果 + 退出码”证明等价。`with-imported-modules` 与 `(modules …)` 在外置后应消失。
- **D2（3 个）**：lambda 内已有外部程序调用，规则是把那一步提成脚本或直接 forkexec；难点在退出码语义（lock-root-password 恒真、user-password 的 `zero?`）与 `switch-script` 同时供 udev 使用。
- **D3（1 个：dbus）**：无程序，保留 `const` 形状，列为统一形状的显式例外。

### 5.2 跨类决策点（需要协调者裁决）

1. **argv 判定口径**：`program-file` 脚本当前 argv 是单元素 store 路径；改成 `guile --no-auto-compile files/scripts/x` 后 argv[0] 与长度都变。若条件是“进程 argv 逐元素不变”，这类服务不能外置成解释器+脚本；若判的是“脚本收到的参数（不含解释器）”，则可以。建议在变换前把口径写死，扫描报告已把 5 个 `program-file` 服务（flatpak-profile-install、cpu-dma-latency、ac-cpu-dma-policy、user-password、beesd）逐个标出。
2. **环境变量**：11 个 L 类用 `#$#~(environ)` 继承运行时环境。S4 目标形状没有环境变量 keyword；显式枚举会漏（`DBUS_SESSION_BUS_ADDRESS`、`XDG_RUNTIME_DIR`、`DISPLAY`、`WAYLAND_DISPLAY`、`XDG_STATE_HOME` 等），保留 lambda 包装又违背“start 只剩构造函数”。这是 G4 开工前必须定的规则。
3. **日志字面量**：S4 允许写死 `/home/brokenshine`，11 个动态日志要逐个确认没有其他用户/多机场景；本仓库是多机档案（W26 机器档案），日志路径写死用户名是否可接受需协调者确认。
4. **`%repo-file` 尚不存在**：目标形状使用 `(local-file (%repo-file "files/scripts/x"))`，但当前仓库没有 `%repo-file`/`%repo-root`，脚本路径都是词法相对路径（`../../tmp/…`、`../../dotfiles/…`）。G4 开工前需要先有 S4 的路径助手，或在本卡里定义临时替代。
5. **`tmp/` 是 tangle 产物**：`tmp/nftables-reconcile`、`tmp/mihomo-run`、`tmp/clipsync.scm`、`tmp/logind-lock-bridge.scm` 都由 `source/config.org` tangle 而来。把脚本移到 `files/scripts/` 必须同步改 org 源（G4c）或由 G4 变换器写回 org，否则下次从 org 重建会覆盖/分叉。
6. **共享脚本**：`switch-script`（hardware.scm:92）同时用于 `ppd-profile-init` 的 start 和 udev `RUN+=`；`nft-reconcile-script` 与 `mihomo-run-script` 由 `render-script` 生成并只被 shepherd 使用。外置规则要区分“只给 shepherd 用”和“还给 udev/其他消费者用”。
7. **构建期求值**：`(spec->pkg "bees")`、`(spec->pkg "smartmontools")` 在构建期解析包；脚本外置后不能把 `spec->pkg` 原样带进运行时脚本，必须插值成 store 路径或作为 argv。mihomo 的 age 密钥与加密订阅同理，`local-file` 依赖不能丢。

### 5.3 验证提示

- 条件 2（脚本内容）：对外置的 S/E 脚本，把原 `program-file`/模板展开文本与新 `files/scripts/` 文件按 gexp 插值后的文本比对；`nftables-reconciler`、`mihomo-daemon` 的 sed 替换要按展开后的 guile 路径逐字节比对。
- 条件 3（argv）：从生成物 `shepherd-<名>.scm` 提取 `make-forkexec-constructor` 的第一参数与 keyword 实参，按 5.2 第 1 条的口径比对；D1 类没有 argv，记录“原实现无进程”。
- 条件 4（未触碰 derivation）：按文件分组做，先做 `lib/system/services.scm` 的 F 样本（smartd）建立基线，再处理 L 类。

## 6. 邻接对象（不在 22 个块内，但 G4 会碰到）

- 4 个 `shepherd-timer`：`lib/system/services.scm:151`（fstrim）、`:161`（guix-gc），`lib/home/services.scm:281`（flatpak-user-update）、`:349`（kb-backup）。它们的第一参数是脚本或 `(file-append …)` 命令，不经过 `make-forkexec-constructor`，本卡不计入 22 个 shepherd-service；G4 的 start 形状收敛是否覆盖 timer 需要另定。
- `tmp/w16-base-entry.scm`、`tmp/config.scm` 里还有 shepherd-service 块，均是 tangle 产物，不属于 `lib/` 扫描集。
- `lib/system/networking.scm` 的 `dispatcher-script`（nm-dispatcher）与 `nftables.conf` 等其他脚本资产不在此清单。
- `lib/home/services.scm` 的 `flatpak-update`、`kb-backup` 两个 program-file 只被 shepherd-timer 引用，不在 22 个块内。

## 7. 当前核对

历史分类、计数与 derivation 哈希随服务增删失效。当前核对读 lib/ 源码中的 provision、requirement 与 auto-start，再从 guix home build 和 guix system build 生成的 shepherd.conf 提取实际加载的服务文件，核对 #:requirement、#:start 与参数。普通服务形状约束见 STRUCTURE.md §S4；图形会话闸门例外见 lib/home/session.scm。

22 个块里只有 4 个（nftables-reconciler、mihomo-daemon、beesd、smartd）已经是“直接 forkexec”形状；11 个是机械 lambda 包装，6 个是进程内 lambda，1 个是 `const` 占位。脚本来源集中在 10 个块：4 个以 `tmp/` 为源（2 个直接引用，2 个由 `render-script` 从 `tmp/` 模板生成）、2 个在 `dotfiles/`、4 个是内嵌 `program-file`，11 个块带 `#$#~` 双 gexp，日志只有 4 个字面量。G4 的规则设计应先裁决 argv 与环境变量口径，再按“拆包装 → 收脚本 → 日志字面化”的顺序分批落地。
