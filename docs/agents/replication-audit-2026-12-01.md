# 新机复刻能力审计报告

审计日期：2026-12-01。审计对象：本仓库（Guix-configs）+ 本机（BrokenShine-Laptop）现场状态。方法：通读 `source/config.org`（3917 行）、`blueprint.scm`、`information.scm` 与运维文档，盘点 $HOME、/data、/var/lib 实际状态，对 dotfiles 双轨逐一核对部署漂移。所有结论均有命令输出佐证。

## 〇、结论先行

**当前距离"新机一键复刻"还很远，但骨架是好的。** 仓库的声明式体系（tmpfs 无状态根 + 显式持久化 + 频道锁 + age 密文入仓）在个人 Guix 配置里属上游水平；问题不在架构，而在三个未闭合的环：**机器特定假设没有参数化、密钥链有自举死锁、数据与登录态从未被纳入迁移视野**。

结构澄清：`blue home` 只部署 Guix Home 用户态 + immutable dotfiles（无需 sudo），**它无法复制系统层**。完整复刻链是 `blue init`（装系统）→ 首次启动 → `blue rebuild`/`blue home` → `blue stow-all` → 密钥与数据迁移。即使全部改进落地，"一个命令"也是一条链而不是 `blue home` 单条命令——除非再包一层编排。

### 各阶段就绪度（0-100，审计评分）

| 阶段 | 就绪度 | 一句话定位 |
|---|---|---|
| P0 装机前置（分区→LUKS→子卷→blue init） | 20 | 分区/加密/子卷/UUID 全靠手工，仓库不提供任何编排 |
| P1 系统层声明（config.org operating-system） | 75 | 构建可复现，但硬绑 Redmi Book 硬件与本机 UUID |
| P2 首启服务链（密钥→代理→网络→服务） | 55 | age 私钥是连环单点，且有代理死锁 |
| P3 用户态与 dotfiles（home + 双轨） | 70 | 大体覆盖，但主题引擎/关键服务/20 个 CLI 孤儿在轨外 |
| P4 数据与登录态 | 10 | 完全无迁移机制，唯一副本数据无异地备份 |

## 一、已验证的关键事实

以下每条都经命令验证，非推测：

1. **`<<dsh-web-service>>` 是悬空引用，且 tangle 静默吞掉**。`config.org:409` 引用了它，全文无对应 `#+NAME` 块；刚生成的 `tmp/config.scm`（12-01 01:36）里 `dsh-web` 完全消失——org-babel 对未解析 noweb 引用**不报错、静默丢弃**。同类隐患无法被 `blue check`（只查括号平衡）发现。`herd status` 里也确实没有 dsh-web。
2. **仓库自身不是单一真源**：2 个未推送提交 + 工作区未提交改动（含 `config.org` 本身、nosdshell 主题相关、`tools/xdg-migrate.sh` 未跟踪）。机器丢了，这些就没了。
3. **guix-daemon 写死 `http-proxy http://127.0.0.1:7890`**（config.org:1976），而 7890 是 mihomo 的端口，mihomo 的订阅解密需要 age 私钥，age 私钥要靠人拷贝——**新机首次 rebuild 下载 substitutes 时代理不存在，直接死锁**。这是复刻链上最锋利的一根刺。
4. **密文环已闭合并入仓**：`mihomo-subscriptions / oo7-keyring / sudo-password / twitter-x / typesafe / wifi-hotspot / wifi-trust` 共 7 个 `.age` 都在仓库里，解密唯一依赖是 `~/.local/share/keys/age`——**该私钥不在任何配置体系内，全仓密文的单点**。当前未发现异地副本（KeePass 库经 Syncthing 同步到手机，但是否收录 age 私钥未确认）。
5. **磁盘前置全手工**：`blue init` 只是 `guix system init scm /mnt`，分区、LUKS、17 条 btrfs 子卷、ESP/swap 的 UUID 与 `information.scm` 对版，全部靠人。`information.scm` 的 4 个 UUID 写死本机盘。
6. **Flatpak 是用户级安装，21 个应用**（QQ/微信/飞书/钉钉/TG/Discord/WPS/Lutris/bottles/kdenlive/krita/LibreOffice/localsend/drawio/PyCharm/Flatseal/ProtonPlus/Warehouse/mangojuice/Upscaler），仅 system packages 里有 flatpak 本体 + 每周六定时 `flatpak update --user`——**应用清单本身不在任何声明里**，新机上一个都不会有。
7. **NM 有 8 个 WiFi 连接**（3B211-2.4G/5G、GXUFE_5G、lab_205、nekDEV_phone、nekohikari_pho、SH_5G、zhenyi-888-5G），密码存在 `/etc/NetworkManager/system-connections/`，该目录持久化在子卷里但**新盘是空的**——首次联网必须手工，而联网又是一切下载的前置。
8. **硬件绑死**（config.org）：tuned 四件套 `redmibook-*` profile + EC `platform_profile` + `bitland-mifs-wmi` 补丁（1556-1608）、`i915-sriov` 核显拆分模块（636）、`kvm_intel.*` 与微码 initrd（614-623）、thermald adaptive（2120）、kanata 按 `"AT Translated Set 2 keyboard"` 设备名匹配（2487）、`/sys/class/power_supply/ADP1` 写死（1617）、`--cores=22`（1975）。
9. **dotfiles 轨外配置**（存在于 $HOME、两轨均未声明、且是用户行为依赖）：
   - `~/.config/nosdshell/`（settings.json、colors.json、user-templates.toml）——**主题引擎核心未纳管，新机全系统配色崩塌**
   - `~/.local/share/adhoc-services/ds-bot.scm`——HOME 有、仓库无，DS Bot 后台服务定义丢失（仓库只声明了 my-distrobox.scm）
   - `~/.config/fish/fish_variables`（universal 缩写）、`keepassxc.ini`（KeeShare 密钥对）、`OpenTabletDriver/settings.json`（手绘板校准）、`obs-studio` 场景、`gtk-3.0/bookmarks`、`~/.config/autostart/magpie.desktop`
   - `~/.local/bin` 20 个孤儿命令：`chrome`（手写 wrapper）、`orgfmt`/`agenote`（pip 产物）、`quicktui-server`（手工 ELF）、`cloudflared`、`affinity`、rustup/pnpm shim、`container-desktop*`（**已断链**，内部写死 `/data/Projects/...`）等
   - 文档漂移：`dotfiles/mutable/AGENTS.md` 登记 `agents/dsh`、`agents/lazydsh`、`agents/zcode` 三个包，**仓库里都不存在**
   - 合规隐患：`~/.local/share/secrets-decrypted/` 存在——按设计明文只该出现在 `$XDG_RUNTIME_DIR`（tmpfs），此目录是陈旧残留或某处在违规写明文，需排查
10. **不可复刻层**（任何方案都自动化不了）：QQ/微信/飞书/TG 等登录态（扫码是设计使然）、指纹 enrollment、Tailscale/Syncthing 设备授权、Steam/MC 正版 token、各 agent 工具（claude/codex/pi/opencode）的会话与 token。
11. **唯一副本数据**（丢了就没了）：`~/Documents/Org` 知识库——kb-backup 服务（config.org:3199-3231）**只做本地 git commit，无远程、无异地**；PrismLauncher 9 个实例存档；waydroid data；bottles 存档；`/data/Games` 里的日系游戏存档；`~/Projects` 下数十个仓库（未推送比例未知）；`LibreNT.qcow2` Windows VM（4.9G，单份）；atuin shell 历史库。

## 二、分层差距详解

### P0 装机前置（就绪度 20）

现状：官方 ISO 启动 → 手工分区/cryptsetup/btrfs 子卷（17 条，名字必须和 `information.scm` 逐字对版）→ 手工改写 4 个 UUID → `bootstrap.sh` 开 shell → `blue init`。任意一步错，init 后系统挂错盘或不起。全过程无脚本、无检查清单、无干跑验证。

差距：(a) 无磁盘编排工具；(b) `information.scm` 是全局 define 而非机器档案，换机=直接改源码，多台机器无法共存于同一仓库。

### P1 系统层声明（就绪度 75）

频道锁 + time-machine 保证构建级复现是扎实的。扣分项：硬件绑定（事实 8）散布在 config.org 各处而非集中在机器档案里；`<<dsh-web-service>>` 式悬空引用无防护；EFI 用 removable 路径（`limine-efi-removable-bootloader`），部分固件不自动认，需 efibootmgr 介入；`/data` 目录修正依赖 rebuild 而非 activation（config.org:918 自述）。

### P2 首启服务链（就绪度 55）

连锁依赖图：`age 私钥` → `mihomo 订阅解密` → `7890 代理` → `guix-daemon 下载` → `rebuild 成功`；同时 `age 私钥` → `oo7 钥匙环自动解锁`、`wifi-trust 匹配` → `手机连电脑/QuickTUI 不被 nftables drop`。私钥不在，一切降级，且降级方式大多是**静默**的（mihomo fail-closed 退出、kanata 不匹配、ADP1 读不到按电池档）。好消息：密码哈希注入机制（`/var/lib/accounts/`）已声明化，README 装机流程第 4 步已写明。

### P3 用户态与 dotfiles（就绪度 70）

`~/.guix-profile` 基本为空，说明用户态包全部走 home 声明——这是好消息。immutable 抽查无 store 链接漂移。扣分集中在事实 9 的轨外清单。另外 fish `config.fish` 存在安装器手工改写痕迹（`config.fish.bak.1784191541`），说明有第三方安装器在直接写部署位。

### P4 数据与登录态（就绪度 10）

无迁移手册、无清单、无备份策略。kb-backup 名不副实（无异地）。`LibreNT.qcow2`、waydroid data、游戏存档均为单份。这一层**永远不可能纯声明式**，但可以做到"清单化 + 一键打包 + 校验"。

## 三、改进方案（四个工作包）

总目标重新定义（可达成的版本）：**新机从 ISO 到行为复现，人工动作收敛为三次——审阅机器档案、导入一次密钥包、放行一次数据 rsync；其余全部声明式/编排化**。

### WP1 机器档案化 + 磁盘编排（P0/P1，约 1.5 天）

1. 新增 `source/machines.scm`：机器档案 alist（主机名、UUID 五件套、内核 cmdline 硬件段、tuned profile 集、kanata 设备模式、电源供应器名、核数、是否 SRIOV）。`information.scm` 改为"当前机器选择器 + 档案查询"，config.org 里所有硬件绑定改从档案取值。**收益：换机=改一行选择器+填一份档案；多机器共存同仓。**
2. 新增 `blue provision <disk>`（Live 环境用，双重确认 + `--dry-run` 默认）：分区 → LUKS2 → btrfs + 17 子卷（直接读 `%btrfs-subvolumes` 生成，单一真源）→ 挂载到 /mnt → 抓取真实 UUID 生成机器档案模板。**把最易错的手工对版变成生成器。**
3. kanata 改设备名模式列表（把"AT Translated Set 2"作为档案字段，支持多模式）；tuned/thermald/微码/SRIOV 全部档案开关化；`ADP1` 改为扫描 `/sys/class/power_supply/*/type` = Mains 的第一项（`ac-cpu-dma-policy` 已有正确先例）。
4. tangle 防护：`blue check` 增加"noweb 引用闭合检查"——提取 main 块全部 `<<ref>>`，对每个验证存在 `#+NAME`，悬空即报错。成本极低，防的就是事实 1 这类静默吞块。

### WP2 密钥链自举（P2，约 1 天）

1. **拆死锁**：guix-daemon 代理改条件化——机器档案增加 `proxy?` 槽位，或更稳的方案：substitute 走无需代理的镜像 + 代理只在 mihomo 就绪后由 herd 服务注入。 init 首次必定 `proxy? #f`，密钥就位后翻 ` #t` 并 rebuild。这样"首次 rebuild 需要下载"不再依赖 mihomo。
2. `secrets` 增加 `export-keyring`/`import-keyring`：把 age 私钥 + ~/.ssh + ~/.gnupg 公钥环 + adbkey + `.windows-serial` + atuin key 打成**对称加密（age -p）单文件包**，口令人脑记。新机一次 `import-keyring` 解开全部。从此密钥迁移从"拷一堆零碎"变成"拷一个文件输一次口令"。
3. WiFi 连接声明化：`wifi-trust.age` 扩成 `wifi-connections.age`（SSID+密码），home activation 或 NM dispatcher 前置生成 `/etc/NetworkManager/system-connections/*.nmconnection`（600 root）。**收益：首次开机即连网，拆掉"联网前置手工"这一环。**
4. 排雷：`secrets-decrypted` 出现在 `~/.local/share` 的违规残留查清来源并修掉。

### WP3 dotfiles 收口 + 应用清单（P3，约 1 天）

1. nosdshell 三分：`settings.json/colors.json` 若是纯用户偏好 → 入 immutable（或 mutable）；`colorschemes/` 若是程序生成缓存 → 明确排除并文档化；`settings.json.bak-*` 类残留清理。这是**复刻体验差距最大单项**。
2. ds-bot.scm 收编进 `dotfiles/mutable/tools/adhoc-services`；修 `mutable/AGENTS.md` 三个幽灵包登记。
3. `~/.local/bin` 孤儿分流：`chrome`/`affinity`/wine handler 等有源价值的手写脚本收进仓库包；pip/rustup/pnpm 类工具链产物在 mutable AGENTS.md 明确登记"由外部工具链管理，不纳管"清单；`container-desktop*` 断链脚本删除。
4. flatpak 声明化：新增 `dotfiles` 或 `source/files` 里的 flatpak 应用清单（21 个 app-id + overrides），home 层加一次性激活服务/定时器执行 `flatpak install --user -y --noninteractive`（幂等，已装则跳过）。**收益：新机应用层自动就位，只剩扫码。**
5. fish_variables 种子化（把依赖行为的 universal 缩写提取为 declarative seed）；keepassxc.ini/obs/OTD 评估入 mutable。

### WP4 数据迁移手册 + 验证演练（P4，约 1 天 + 半天演练）

1. `docs/operations/machine-migration.md`：唯一副本清单（本报告事实 11 为底稿）+ 每项 rsync/scp 命令 + 体量预估 + "复刻验收清单"（新机上逐条核对的脚本化检查，如 `flatpak list` 对比、服务 herd status 全绿、密钥环解锁成功）。
2. kb-backup 补远程：`~/Documents/Org` 推私有远端（codeberg private 或自托管），或并入 Syncthing 手机副本体系。**这是当前唯一"天天在写入却零异地副本"的高价值数据。**
3. VM/备用机端到端演练一次：`blue provision` → init → 首启 → rebuild → home → stow-all → import-keyring，掐表记录人工介入点，回流修文档。

### 工作量合计

| 工作包 | 预估 | 风险 |
|---|---|---|
| WP1 机器档案+磁盘编排 | 1.5 天 | 分区工具需真机演练，写错即毁盘——必须 dry-run 默认 + 双重确认 |
| WP2 密钥链自举 | 1 天 | 代理切换方案要在真机验证 substitute 可达性 |
| WP3 dotfiles 收口 | 1 天 | nosdshell 配置语义需先搞清哪些是状态哪些是偏好 |
| WP4 手册+演练 | 1.5 天 | 演练依赖有 spare 机器或 VM 环境 |
| **合计** | **约 5 天** | 并行/借助 agent 可压缩到 2-3 天 |

### 永远自动不了的（设定正确预期）

- 登录态：QQ/微信/飞书/钉钉/TG/Steam 扫码重登，浏览器 profile 可整体拷贝但 cookies 有设备绑定的部分仍会掉
- 指纹/人脸、Tailscale 设备授权、Syncthing 设备配对：协议设计使然
- 换新**型号**机器（非同款 Redmi Book）：WP1 后仍需人工审一遍硬件档案（GPU 厂商变了则内核参数/微码/SRIOV 段都要人判），这不是工具能替代的
- 游戏存档与 waydroid：只能整体拷贝，无法声明

## 四、立即可做的免费动作（不等方案评审）

1. `git push` 本仓库（2 个未推送 commit + 工作区改动先 commit）
2. 确认 age 私钥有无异地副本；没有就立刻存一份进 KeePass（它经 Syncthing 到手机）
3. `~/Documents/Org` 加远程推一次
4. 删掉已断链的 `container-desktop*`

---

## 五、实施进度（2026-12-01 当日）

### 已完成

| 工作包 | 交付物 | 验证 |
| ------ | ------ | ---- |
| 灭火 | 断链孤儿 `container-desktop*` 移至 `.agents/workfile/audit-tmp/removed-orphans/` | — |
| WP1 机器档案 | `source/machines.scm`（硬件档案 + 选择器 + 取值函数）；`config.org` 的主机名、内核平台参数、SRIOV 模块、微码、tuned profile 与映射、AC 电源节点、外设 VID:PID、guix 并行度与代理全部改为读档案 | `blue check` 通过；`guix system build --dry-run --no-substitutes` 生成 system derivation |
| WP1 静默块防护 | `blue check` 新增 noweb 悬空引用检查（`blueprint.scm`），当场抓出 `<<dsh-web-service>>` 并清理 | 故意悬空时 `[ERROR]` 命中 |
| WP1 装机手册 | `docs/operations/machine-provision.md`（分步命令 + 首启顺序 + 验收清单）、`tools/provision-check.sh`（只读核对） | 对 `/` 运行输出符合预期 |
| WP2 密钥自举 | `secrets export-keyring` / `import-keyring`（口令包、冲突备份、权限归一、路径校验） | `--dry-run` 输出正确，`bash -n` 通过 |
| WP2 WiFi | `secrets wifi-capture` / `wifi-render`（NM 连接 ↔ 密文 ↔ `.nmconnection`） | 语法与帮助输出正确 |
| WP2 死锁拆解 | `guix-http-proxy` 进档案，首装可置 `#f` | 求值通过 |
| WP3 nosdshell | 新建 `dotfiles/mutable/nosdshell/`（折叠 stow，纳管 settings.json 与 user-templates.toml，运行期状态 gitignore） | stow 模拟通过 |
| WP3 flatpak | `source/files/flatpak/apps.list`（21 个应用）+ README + `flatpak-profile-install` 幂等 one-shot 服务 | 清单与 `flatpak list` 逐行一致 |
| WP3 文档收口 | 删除已退役的 dsh/lazydsh/zcode 文档；修正 `mutable/AGENTS.md` 幽灵包；新增 `config.fish`；收编 `ds-bot.scm` | `blue check` 通过 |
| WP4 迁移 | `docs/operations/machine-migration.md`（三类清单 + 命令）；kb-backup 有远程时自动推送 | 求值通过 |

### 需要人工执行（不在仓库内）

1. `git push` 仍被 codeberg 认证挡住，`~/Documents/Org` 尚未配置远程。
2. `secrets export-keyring` 需本人设定口令并执行；导出件与口令分开保存。
3. `sudo secrets wifi-capture` 需 root 读 NM 连接文件。
4. nosdshell 首次纳管：`mv ~/.config/nosdshell ~/.config/nosdshell.pre-stow && blue stow nosdshell`。
5. immutable 侧改动（`config.fish` 等）与 `source/config.org` 的改动需 `blue home` / `blue rebuild` 才落到运行系统。
