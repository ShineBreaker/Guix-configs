---
name: linux-networking
description: "Linux 主机网络的两类工作：给其他设备开 WiFi 热点（让流量过本机代理、与本机服务互通），以及诊断多跳 TCP 链路（rootless 容器 / VM / DNAT / 端口转发）为什么连不上。触发：开热点 / 手机连电脑 / hotspot / 客户端上不了网 / nc 通了但应用连不上 / RDP-VNC-SSH-DB 中途失败 / NAT 计数器为 0——任一出现即调用。"
---

# Linux 网络：热点接入与多跳排障

两类问题共享同一套判据：**先确认拓扑，再逐跳取证，最后才改配置**。不要从最显眼的一层（代理、防火墙）开始猜。

## 先分诊

| 用户说 | 走 | 读 |
| --- | --- | --- |
| 开热点给手机/其它设备，客户端要过代理 | 热点流程 | `references/hotspot.md` |
| 热点起不来、客户端拿不到 IP、访问不到本机服务 | 热点排障 | `references/hotspot.md` |
| `nc -zv` 成功但应用报 reset/timeout，或端口转发链路不通 | 多跳 TCP | `references/tcp-hops.md` |

## 热点：先决侦察（缺一步就会白忙）

1. **并发能力**：`iw list` 的 `valid interface combinations`。有 `#{ managed } <= 1, #{ AP ... } <= 1, #channels <= 1` 才可 STA+AP 并发，且 AP 必须跟 STA 同信道。
2. **信道是否允许 AP**：`iw phy` 里目标信道带 `no IR` 就起不来。常见形态是 5G 全段 `no IR`、2.4G 可用——把 STA 切到 2.4G，而不是 patch hostapd。
3. **接口隔离顺序**：先写 udev 规则（`ENV{NM_UNMANAGED}="1"`，放 `/run/udev/rules.d/`），再建 AP 接口。反了必被 NetworkManager 抢走，之后 `ip link set up` 报 `Device or resource busy`。
4. **代理是否自动接管**：TUN 型代理已有「非 lo 入接口 → TUN 表」的 `ip rule` 时，转发流量天然过代理，不需要 tproxy/NAT。用 `ip rule` 和 `ip route show table 2022` 确认。
5. **防火墙**：热点接口加入 `forward_ifaces` 与 `hotspot_ifaces`，**不要**加进 `trusted_ifaces`（会扩大主机入站面）。

本机优先用已入仓的 `hotspot on|off|status`；没有仓库时再用 `references/hotspot/hotspot-2g4.sh` 模板。sudo 由用户执行，agent 只做只读验证。

## 多跳 TCP：五跳验证

任何跨命名空间/端口转发/NAT 的链路，逐跳验证，不跳步：

| 跳 | 证据 | "通"只等价于 |
| --- | --- | --- |
| 1 host listener | `ss -ltnp` | 有进程 accept SYN，不证明后端 |
| 2 host → client | `nc -zv host PORT` | 只到转发入口 |
| 3 container entry | `podman exec ... ss -ltn` / `nc` | 容器侧真有 listener |
| 4 NAT/forward | `iptables -t nat -L -n -v` | 计数器 > 0 才证明包到过这一行 |
| 5 real backend | guest 内 `nc` / `netstat` | 协议端口真实暴露 |

判定失败点时用错误码定位：`Connection refused` = 该跳无 listener；`timed out` = 静默丢弃；`reset by peer` = 已接收但下游拒绝；`BIO_read retries exceeded` = 应用层超时，先绕开代理复跑看形态是否变化。

**多套 VM/容器并存时先确认目标**：`ps -eo pid,cmd | grep qemu`、`podman ps -a`、`podman port`，列出每个候选再问用户，不要默认其中一台。

## 共同纪律

- **先只读**：`ss`、`iw`、`ip rule`、`nft list`、`podman inspect`、计数器。改配置前把拓扑和目标写下来。
- **sudo 边界**：需要 root 的步骤写成幂等脚本交给用户；agent 不直接提权。
- **一次只改一层**，并为每条修复写明验证方法。
- **不要把"命令返回成功"当证据**：`nc` 成功只代表入口，`flatpak list` 有包不代表能启动，热点进程活着不代表客户端能出网。

## References

- `references/hotspot.md` — 热点全流程：并发/频段侦察、udev 隔离、hostapd/dnsmasq 配置、nft 放行、客户端互通与 DNS 顺序。
- `references/hotspot/hotspot-2g4.sh` — 可直接改参数使用的 start/stop 脚本。
- `references/tcp-hops.md` — 五跳方法论、错误码字典、跨命名空间工具、多 VM 定位、完整反模式清单。
- `references/rdp-via-dockur-windows.md` — tcp-hops 方法论的完整实战案例：xfreerdp 连 dockur/windows podman 容器，逐跳定位 rootlessport → DNAT → QEMU tap 链路。
