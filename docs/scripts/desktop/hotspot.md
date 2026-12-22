<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# hotspot — 一键启停 WiFi 热点（2.4G，客户端流量走 FlClash TUN 代理）

`dotfiles/mutable/tools/hotspot/.local/bin/hotspot` · Guile · mutable（`guix-center mutable-stow deploy package=tools/hotspot`，改源即生效）· 手动调用，非 root 自动 `sudo` 重入

## 用法

```console
$ hotspot on       # 启动；须先连 2.4G WiFi（AP 与 STA 同信道，见下）
$ hotspot off      # 关闭，清理接口、udev 规则、nft 放行与 pid 文件
$ hotspot status   # 默认动作：接口、进程、防火墙放行、客户端租约
```

SSID 与密码存于 secrets 体系的 `wifi-hotspot.age` 条目（`secrets set wifi-hotspot SSID '热点名'` / `secrets set wifi-hotspot PSK '密码'`；文件缺失时 `on` 会打印这两条命令）；网关固定 `10.42.0.1`，DHCP 池 `10.42.0.50-150`。

## 实现与约束

- **仅 2.4G，与 STA 同信道**：网卡并发组合是 `#{ managed } <= 1, #{ AP, ... } <= 1, #channels <= 1`——AP 必须与 STA 同信道，`on` 直接取 STA 当前信道。5G 不可用：本卡是 LAR（固件自管监管域），用户态 `iw reg set` 对 self-managed phy 无效，5G 信道永远 no IR，起不了 AP（曾评估过内核并发发射豁免路线，上游只为 P2P-GO 设计，打通需改内核源码，成本过高已放弃）；STA 不在 2.4G（2400-2494 MHz）时拒绝。
- **udev 隔离新接口**：`uap0` 出现的瞬间 NetworkManager 会把它交给 wpa_supplicant 强转 station 并独占，之后的 `ip link set up` 报 `RTNETLINK answers: Device or resource busy`。脚本先写 `/run/udev/rules.d/75-hotspot-uap0.rules`（`ENV{NM_UNMANAGED}="1"`，内存盘、重启即失），再建接口；`off` 时删除规则。
- **dnsmasq 只绑网关地址**：dnsmasq 用 `listen-address=10.42.0.1` + `except-interface=lo` + `bind-interfaces` 只绑热点网关，不监听 `127.0.0.1`；上游设 `server=223.5.5.5#53`，由 FlClash TUN 的 `dns-hijack: any:53` 劫持并返回 fake-ip（FlClash 不在本机监听 53 端口）。
- **nft 放行**：接口加入 `inet filter forward_ifaces` 集合以允许客户端转发，并加入 `hotspot_ifaces` 只放行本机 DNS 入口；`on` 同时创建 root-owned `/run/nftables-dynamic/hotspot-uap0` 标记，`off` 时删除标记并从两个集合移除。规则集开机一次性加载，运行期只做集合增删；reconciler 只有在标记和 `uap0` 同时存在时才恢复成员，不把热点接口的全部主机端口暴露出去。
- **代理接管转发流量**：客户端流量经 FlClash 的 auto-route 策略路由进入表 2022 → `FlClash` TUN，无需 tproxy 或 NAT；DNS 由 dnsmasq 转发到 `223.5.5.5:53`，在 TUN 层被劫持返回 fake-ip。客户端访问本机服务不是热点默认能力：`hotspot_ifaces` 只放行 DNS/DHCP，其他主机端口仍被 input 链丢弃。
- **依赖获取**：hostapd / dnsmasq 不在系统 profile，脚本先查 `PATH`，找不到就用仓库 `channel.lock` 通过 `guix time-machine ... build` 取 store 路径（一次性使用，不持久安装）。
- **运行时文件**：hostapd 配置（含明文 PSK）、dnsmasq 配置与二者 pid 文件放 `/run/hotspot/`（root 创建，权限 700）。不放 `/tmp`：world-writable 目录下本地用户可预置同名实体文件截获 root 写入的凭据，或预置 pid 诱导 `stop` 误杀进程。

## 排障

- `uap0` 被强转成 `managed`：udev 规则未生效——确认 `/run/udev/rules.d/75-hotspot-uap0.rules` 内容与 `udevadm control --reload` 执行成功。
- hostapd 报 `Could not determine operating frequency`：`hw_mode` 与 `channel` 的频段不匹配（2.4G 用 `g`、5G 用 `a`）。
- dnsmasq 报 `failed to create listening socket for 127.0.0.1`：缺少 `listen-address` / `except-interface=lo` 限定。
- 客户端连上但不通：依次查 forward 链（接口是否在 `forward_ifaces`）→ `ip rule` 与 `ip route show table 2022`（是否进 TUN）→ 客户端 DNS 是否指向网关。
