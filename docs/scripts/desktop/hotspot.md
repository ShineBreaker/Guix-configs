<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# hotspot — 一键启停 WiFi 热点（2.4G，客户端流量走 FlClash TUN 代理）

`dotfiles/mutable/tools/hotspot/.local/bin/hotspot` · Guile · mutable（`guix-center mutable-stow deploy package=tools/hotspot`，改源即生效）· 手动调用，非 root 自动 `sudo` 重入

## 用法

```console
$ hotspot on       # 启动；须先连 2.4G WiFi（AP 与 STA 同信道，见下）
$ hotspot off      # 关闭，删除 NetworkManager 连接与 uap0 接口
$ hotspot status   # 默认动作：接口、NM 设备状态与活动连接
```

SSID 与密码存于 secrets 体系的 `wifi-hotspot.age` 条目（`secrets set wifi-hotspot SSID '热点名'` / `secrets set wifi-hotspot PSK '密码'`，脚本经 `secrets get` 读取）；网关固定 `10.42.0.1`，DHCP 与 DNS 由 NetworkManager 的 shared 模式自动管理。

## 实现与约束

- **仅 2.4G，与 STA 同信道**：网卡并发组合是 `#{ managed } <= 1, #{ AP, ... } <= 1, #channels <= 1`——AP 必须与 STA 同信道，`on` 直接取 STA 当前信道。5G 不可用：本卡是 LAR（固件自管监管域），用户态 `iw reg set` 对 self-managed phy 无效，5G 信道永远 no IR，起不了 AP；STA 不在 2.4G（2400-2494 MHz）时拒绝。
- **NetworkManager 原生 AP**：`on` 用 `iw dev $wifi interface add uap0 type __ap` 创建虚拟接口，等待 NetworkManager 识别后设为受管，再通过 `nmcli connection add ... mode ap` 创建连接（`band bg`、当前 STA 信道、WPA2-PSK、`ipv4.method shared`、`ipv4.addresses 10.42.0.1/24`）并 `nmcli connection up`。AP 认证、DHCP 与 DNS 由 NetworkManager 自动接管；`off` 执行 `nmcli connection down/delete` 与 `iw dev uap0 del`。
- **防火墙放行**：接口放行由系统 nftables 规则集的静态 guest 接口集合 `guest_ifaces`（含 `uap0`）负责，脚本不操作 nft 集合。
- **代理接管转发流量**：客户端流量经 FlClash 的 auto-route 策略路由进入表 2022 → `FlClash` TUN，无需 tproxy 或 NAT；DNS 由 NetworkManager shared 模式的 dnsmasq 提供，上游查询经 FlClash TUN 的 `dns-hijack: any:53` 劫持返回 fake-ip。客户端访问本机服务不是热点默认能力：input 链只放行 DNS/DHCP，其他主机端口仍被丢弃。
- **运行时状态**：无 `/run/hotspot/` 配置与 pid 文件；接口与连接状态全在 NetworkManager 与内核中，`status` 仅查询 `iw` 与 `nmcli`。

## 排障

- `hotspot on` 报不在 2.4G：先让 STA 连到 2.4G WiFi，再重试；5G 下 AP 与 STA 无法同信道。
- `uap0` 未接管或 `nmcli connection up` 失败：确认 `iw dev uap0 info` 类型为 AP，且 `nmcli device status` 中 `uap0` 受管；检查 NetworkManager 日志与 `nmcli connection show hotspot`。
- 客户端连上但不通：依次查 nftables forward 链（`uap0` 是否在 `guest_ifaces`）→ `ip rule` 与 `ip route show table 2022`（是否进 TUN）→ 客户端 DNS 是否指向网关。
