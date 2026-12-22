# 系统机制注记

## 系统层机制注记

- **内核与网络协议栈**：加载 `ip_tables` / `iptable_nat` 作为兼容层，供 Libvirt 与 Podman 网络后端使用，与 nftables 主规则集并存。`zswap.compressor=zstd` 在内核 cmdline 阶段早于用户态 modprobe，故启动先用内置算法，待 zstd 模块加载后由 `zswap-zstd` 服务在运行时切换。`sysctl` 侧设 `default_qdisc=fq` 保障 BBR pacing，设 `tcp_rmem` / `tcp_wmem` 缓冲三元组避免高 BDP 链路受限，设 `dirty_writeback_centisecs=1500` 减少空闲时 SSD 唤醒。
- **启动与清理服务**：`/tmp` 挂载在持久 Btrfs 子卷，用 `/run/cleanup-tmp-done` 标记保证单次开机只清一次；`cleanup-/tmp-prereq` 前置注入 `user-processes`，保证所有用户服务启动前 `/tmp` 已就绪。Udev 动态规则必须用 `file->udev-rule` 包装成标准目录派生结构。电源调优由 `tuned` + `tuned-ppd` 承担：本机 profile 在 `files/tuned/`，AC/电池自动换档由 tuned-ppd 的 battery detection 驱动，`powerprofilesctl` 与桌面电源档 UI 走其 D-Bus 兼容层。
- **账户密码（tmpfs 根）**：`/etc/shadow` 每次开机由 activation 重建，`password #f` 落为锁定标记，运行期 `passwd` 的改动不跨重启。主力用户密码由 `user-password` 一次性服务在启动时从 `/var/lib/accounts/<username>.password-hash`（root 600，@data 持久化）经 `chpasswd -e` 原样注入，文件缺失或非法则保持锁定；`root` 由 `%system-users` 里继承 `%root-account` 时设的 `(password #f)` 恒为锁定。
- **账号 uid 漂移与 MySQL 数据目录**：`/etc/passwd` 同样每次开机重建，服务账号的 uid/gid 按账号清单顺序从 999 往下分配；清单顺序一变，`/var/lib/mysql` 的既有文件就不再属于 `mysql`，mysqld 以 `mysql` 身份启动时对 `aria_log_control`、`ibdata1` 报 `Permission denied`，插件初始化失败后以退出码 1 反复退出，客户端只能看到连接被拒绝（os error 111）。`mysql-datadir-owner` 在激活期把这些文件的属主同步到当前 `mysql` 账号，属主一致时不写，故数据目录跨账号重编号自愈；账号清单变动后若来不及重建，手动等价操作是 `sudo chown -R mysql:mysql /var/lib/mysql` 再 `sudo herd restart mysql`。
- **桌面与会话**：TTY1 留给内核消息，TTY2-6 走 kmscon，TTY7 跑 Greetd 图形登录。Elogind 默认忽略硬件休眠键，由 `50-hibernate.rules` 授权本地活跃用户。

## 网络与防火墙

- **nftables（接口信任模型）**：规则集由 `nftables-service-type` 开机全局加载，input/forward 默认 drop，仅放行 DHCP、ICMP、established/related 与 Tailscale WireGuard 端口（udp 41641）。`trusted_ifaces` 集合只为可信 WiFi 的 SSH、dsh web 与代理端口（tcp 22、3080、7890）提供入站访问；`forward_ifaces` 单独承载 `virbr0`、`waydroid0`，热点运行时在 root 标记存在且 `uap0` 接口存在时加入 `uap0`，避免把转发权限误用于主机 input。Tailscale 只开放明确的 TCP 服务端口，不作为通用转发接口。NetworkManager dispatcher 只动态增删 `trusted_ifaces` 元素，**绝不执行 `flush ruleset`**；nftables reconciler 只根据 root-owned 运行时标记恢复动态成员。
- **WiFi 信任白名单**：以 NM Profile 名（`CONNECTION_ID`，非 SSID）为准，存在加密文件 `wifi-trust.age` 中。Dispatcher 脚本在内存管道里解密比对、不落盘明文；私钥缺失时只按不可信处理，不阻断联网。脚本经 activation 装到 `/etc/NetworkManager/dispatcher.d/10-trusted-ssid`（该目录是持久挂载点，规则文件随系统代原子切换），并在 `/run/nftables-dynamic/trusted/` 写入仅供 root 使用的运行时标记，让 nftables reconciler 能在规则重载后恢复可信接口，同时清理已消失的接口。
- **WiFi 省电策略（`nm-powersave-conf`）**：连接时恒不省电（低延迟、远程操控优先）。NM 每次连接都把省电重置为开启，用 dispatcher 在 up 事件补救会被 NM 默认行为覆盖，故改为在 NM `[connection]` 段写默认 `wifi.powersave=2` ，由 activation 装到 `/etc/NetworkManager/conf.d/wifi-powersave.conf` （旧的 `20-wifi-powersave` dispatcher 已删，activation 会清理残留）。AC/电池切换由 tuned profile 写 `/sys/module/iwlmvm/parameters/power_scheme` （1=active / 3=低功耗）。注意 `[connection]` 段枚举与 profile 属性不同：0=NM默认 1=ignore 2=disable省电 3=enable省电。
- **OpenSSH**：显式声明 `permit-root-login 'prohibit-password` ，root 锁密码、仅密钥登录，防上游默认漂移。
- **FlClash 代理**：`flclash-service-type` 以 root Shepherd 服务运行上游特权 Helper（`FlClashHelperService`），按配置的 `user` 启动 `FlClashCore`（euid 0）并加载 `tun` 内核模块，使桌面端 TUN 模式可用；activation 创建 Helper 所需的 `/run/flclash` 目录与 unit 标记，`flclash-bin` 由系统 profile 提供。订阅、规则与 DNS（fake-ip）在 FlClash 应用内管理，配置与数据位于 `~/.local/share/com.follow.clash`，混合端口 `7890` 供 `guix-daemon` 的 `guix-http-proxy` 使用。

## 用户层与自定义包

- **D-Bus 总线**：`home-dbus-service-type` 在用户 Shepherd 里跑固定地址的会话总线（`$XDG_RUNTIME_DIR/bus`）并声明 `DBUS_SESSION_BUS_ADDRESS`，图形会话、Shepherd 服务与 TTY/ssh 登录共用一条；greetd 的会话命令是登录器 `files/scripts/niri-session-launch`，等总线可连接后再 exec niri（总线不可连接时先 `herd restart dbus` 再等一轮，两轮各 15 秒都未就绪则回退 `dbus-run-session`）。
- **会话环境**：静态变量只在 `lib/home/environment.scm` 声明，经 `~/.profile` 进入会话根、Shepherd 守护进程与登录 shell；合成器的运行期变量由 niri 配置里的一条 `herd set-environment graphical-session …` 交给 Shepherd 闸门 `graphical-session`（`lib/home/session.scm`），该动作写入环境后启动闸门与依赖它的已启用服务；依赖服务经 `session-start` 在启动时读取，登出时随闸门一并停止。niri 配置只保留这一条环境握手，不再承载自启动：`lib/home/desktop.scm` 的 Shepherd 服务接管 `oo7-daemon`（`files/scripts/oo7-daemon-start` 用 `secrets` 解锁，见 `docs/scripts/desktop/oo7-daemon.md`）、`xdg-autostart`（one-shot `dex -a`，拉取 `~/.config/autostart` 与 profile/系统 XDG autostart 条目的 FlClash、magpie、fcitx5、kdeconnectd、nm-applet）、`nosd-portal`、`clipsync`、`mpris-proxy`、`poweralertd` 等；niri `--session` 自己会把显示变量导入 D-Bus 激活环境（`docs/scripts/desktop/niri-session-launch.md`）。`nosdshell` 的 ClipboardService 在 `enableClipboardHistory` 开启时自行运行 `wl-paste --type text/image --watch cliphist store`，不再在 niri 里重复拉起。
- **Emacs 服务**：以 `emacs --fg-daemon` 常驻，相关包隔离在 Emacs 专属 profile。
- **自定义包**：自定义替换包变量在 `lib/shared/packages.scm`，包集合在 `packages/home-custom.scm`。
- **指纹识别栈**：Goodix `27c6:689a` 需要 libfprint ≥1.94.9 的 `goodixmoc` 驱动，故定制了 libfprint 与 fprintd 变体包；PAM 层面把 `pam_fprintd.so` 作为 sufficient 规则插在 `pam_unix` 之前，实现指纹优先、密码兜底。
