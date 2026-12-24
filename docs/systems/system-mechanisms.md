# 系统机制注记

## 系统层机制注记

- **内核与网络协议栈**：采用本机正向白名单 `files/kernel/redmibook-minimal.defconfig` 与通用/设备语义 pin，内建 `CRYPTO_ZSTD`、`ZSWAP`（默认 zstd）、`BBR3`（默认拥塞控制）、`sch_fq`、`BTF`、`sched_ext`、`Rust Binder` 与 `Btrfs`。加载 `ip_tables` / `iptable_nat` 作为兼容层，供 Libvirt、Podman 与 Waydroid 网络后端使用，与 nftables 主规则集并存。`sysctl` 侧设 `default_qdisc=fq`、`tcp_congestion_control=bbr3`、`tcp_slow_start_after_idle=0`、`netdev_budget=600`/`8000` 与 `tcp_rmem`/`tcp_wmem` 16 MiB 缓冲三元组；`vm.*` 设 `swappiness=10`、`vfs_cache_pressure=100`、`watermark_scale_factor=10`、`stat_interval=1` 与 `dirty_writeback_centisecs=1500`，抑制无效换出抖动与 SSD 唤醒。
- **存储与加密**：LUKS2 通过 `clevis-luks-device-mapping` 启用 `--allow-discards` 与 `--perf-no_read_workqueue`/`--perf-no_write_workqueue` 降低 dm-crypt 延迟并使每周 `fstrim` 透传生效；Btrfs 采用 `compress=zstd:1,discard=async` 与 `no-atime` 挂载标志；NVMe 经 udev 设为 `none` 调度器。
- **启动、清理与电源**：`/tmp` 挂载在持久 Btrfs 子卷，用 `/run/cleanup-tmp-done` 标记保证单次开机只清一次；`cleanup-/tmp-prereq` 前置注入 `user-processes`，保证所有用户服务启动前 `/tmp` 已就绪。电源调优由 `tuned` + `tuned-ppd`（含 `files/tuned/` 本机 profile 与 AC/电池切换）配合 `thermald` 承担。
- **实时音频链路**：PAM 为 `@audio` 授予 `rtprio 90`、`nice -15` 与 `memlock unlimited`；PipeWire 与 pipewire-pulse 走原生 `RLIMIT_RTPRIO` 获取 `SCHED_FIFO`（88/85），并配置 `quantum 64`、cava 延迟限幅 `64/48000` 与 WirePlumber ALSA 低延迟规则；系统一次性服务 `audio-irq-affinity` 将 `AudioDSP` 中断固定至独立 P 核并避开无线与 USB 中断。
- **账户密码与 MySQL UID（tmpfs 根）**：`/etc/shadow` 每次开机由 activation 重建，`password #f` 落为锁定标记，主力用户密码由 `user-password` 一次性服务从 `/var/lib/accounts/<username>.password-hash`（root 600）经 `chpasswd -e` 注入；`root` 恒为锁定。`%mysql-service-type` 固定 `mysql` 账号为 `uid=979` / `gid=968`，与持久 `/var/lib/mysql` 属主恒定一致。
- **桌面与会话**：TTY1 留给内核消息，TTY2-6 走 kmscon，TTY7 跑 Greetd 图形登录。Elogind 默认忽略硬件休眠键，由 `50-hibernate.rules` 授权本地活跃用户。

## 网络与防火墙

- **名称解析（NSS）**：`%name-service-switch` 为 `files mdns_minimal [NOTFOUND=return] dns [!UNAVAIL=return]`，保留 `.local` mDNS 能力且不回落尾部全局 `mdns` 避免 5–10 秒超时。
- **nftables（静态访客 + 可信接口模型）**：规则集由 `nftables-service-type` 开机全局加载，input/forward 默认 drop，仅放行 DHCP、ICMP 与 established/related。`guest_ifaces` 为静态集合 `{ "virbr0", "waydroid0", "uap0" }`，统一承载虚拟接口与热点的 DNS/DHCP 入站及隔离出站转发；`trusted_ifaces` 为动态集合，仅向可信 WiFi 放行 SSH（tcp 22）；forward 与非 `lo`/`FlClash` 出站 postrouting 启用 `tcp option maxseg size set rt mtu` 按路径 MTU 钳制 MSS。NetworkManager dispatcher 按接口 up/down 动态增删 `trusted_ifaces` 元素，事件驱动的 `nftables-trusted-restore` Shepherd 服务在 `nftables` 与 `networking` 启动或重启后同步当前活动可信 WiFi，**绝不执行 `flush ruleset`**。
- **WiFi 信任白名单**：以 NM Profile 名（`CONNECTION_ID`）为准，存在加密文件 `wifi-trust.age` 中。Dispatcher 脚本在内存管道里解密比对、不落盘明文；私钥缺失时只按不可信处理，不阻断联网。脚本经 activation 装到 `/etc/NetworkManager/dispatcher.d/10-trusted-ssid`。
- **WiFi 省电与队列策略**：NM `[connection]` 段写默认 `wifi.powersave=2`（`/etc/NetworkManager/conf.d/wifi-powersave.conf`），`modprobe.d/iwlmvm.conf` 静态配置 `power_scheme=1`（内核模块参数运行期只读）；udev 规则 `80-flclash-fq.rules` 在 `FlClash` TUN 创建时配置 `fq` 队列。
- **OpenSSH**：显式声明 `permit-root-login 'prohibit-password`，root 锁密码、仅密钥登录。
- **FlClash 代理**：`flclash-service-type` 以 root Shepherd 服务运行上游特权 Helper（`FlClashHelperService`），按配置的 `user` 启动 `FlClashCore`（euid 0）并加载 `tun` 内核模块，使桌面端 TUN 模式可用；混合端口 `7890` 供 `guix-daemon` 的 `guix-http-proxy` 使用。

## 用户层与自定义包

- **D-Bus 总线**：`home-dbus-service-type` 在用户 Shepherd 里跑固定地址的会话总线（`$XDG_RUNTIME_DIR/bus`）并声明 `DBUS_SESSION_BUS_ADDRESS`；greetd 的会话命令是 `files/scripts/niri-session-launch`，清理旧 at-spi 进程并等待总线就绪（超时先 `herd restart dbus` 重建 socket，仍未就绪才回退 `dbus-run-session`）后 `exec niri --session`。
- **会话环境**：全局静态变量集中在 `lib/home/environment.scm`，经 `~/.profile` 进入会话根、Shepherd 与登录 shell。`lib/home/session.scm` 声明 `graphical-session`、`wayland-display` 与 `x11-display` 三个会话闸门；合成器经 `herd set-environment graphical-session …` 写入运行期变量并批量拉起依赖服务，退出时由 `graphical-session-watch` 停掉闸门及全部图形依赖。`oo7-daemon` 由 Shepherd 独占管理（经 `~/.local/share/dbus-1/services/org.freedesktop.secrets.service` 屏蔽 D-Bus 并发激活），由 `files/scripts/oo7-daemon-start` 经 `secrets` 喂入密码并直接 `exec oo7-daemon --replace [--login]` 接管总线名。
- **Emacs 服务**：以 `emacs --fg-daemon` 常驻，相关包隔离在 Emacs 专属 profile。
- **自定义包**：自定义替换包变量在 `lib/shared/packages.scm`，包集合在 `packages/home-custom.scm`。
- **指纹识别栈**：Goodix `27c6:689a` 使用定制 libfprint 与 fprintd 变体包，PAM 中将 `pam_fprintd.so` 置为 `sufficient` 置于 `pam_unix` 之前，实现指纹优先、密码兜底。
