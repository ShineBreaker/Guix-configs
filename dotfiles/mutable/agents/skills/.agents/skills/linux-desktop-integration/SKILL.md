---
name: linux-desktop-integration
description: "Linux 桌面应用的集成与运行排障总入口：应用打不开/链接不跳转、输入法失灵、Wine 自定义协议回调丢失、flatpak 更新损坏、Electron 在 Guix/Nix 上缺库、GUI 自动化点击失效。触发：xdg-open 无反应 / xdg-desktop-portal / flatpak 打不开文件或 URL / Electron 中文打不出来 / OAuth 回调回不来 / flatpak update 报对象缺失 / Electron 容器缺 libglib / 真机桌面自动化——任一出现即调用，先在本文件定位链路，再读对应 references。"
---

# Linux 桌面应用集成与运行

桌面问题的共同结构：**应用 → 启动器 → 中间层（portal / IME / 协议 handler / 容器运行时）→ 桌面会话**。每一层都有自己的环境变量和注册表。先定位断在哪一层，再读那一层的深挖文档；不要从最熟的一层开始改。

## 先分诊（30 秒）

| 症状 | 断点 | 读 |
| --- | --- | --- |
| 容器/沙箱里点链接没反应、`no DISPLAY` | distrobox → host 转发 | `references/distrobox.md` |
| flatpak/snap 打不开文件或 URL、portal 接口缺失、niri 截屏黑屏 | xdg-desktop-portal 后端路由 | `references/portals.md` |
| Electron/Chromium 打不出中文、候选框不跟随 | IME 环境或 Electron flag | `references/electron-ime.md` |
| Wine 应用登录后浏览器回不来、报 already running | 自定义协议 handler / DBus 总线 | `references/wine.md` |
| Guix 上 Electron 二进制报 `libglib-2.0.so.0` 缺失、窗口不出现 | FHS 容器运行环境 | `references/electron-fhs.md` |
| `flatpak update/repair` 报对象缺失、prune 失败 | 本地 ostree 仓库 | `references/flatpak.md` |
| 要驱动真实桌面（点击/移动/截图）验证 GUI | cua-driver 通道 | `references/wayland-automation.md` |

## 动手前的共同检查

1. **读进程真实环境，不读 shell 里的 export。** 目标应用的环境在 `/proc/<pid>/environ`；启动器和 session 的环境经常不同。对比正常/异常两个进程的完整 env diff，比猜变量快。
2. **确认文件属于哪条部署轨。** Guix Home 的 immutable 副本在 store，改 `~/.config` 里的软链不会持久；mutable 由 Stow 直链源文件。改错轨等于没改。
3. **先只读取证，再动配置。** portal 用 `busctl --user introspect`，IME 用 `fcitx5-diagnose` + `/proc`，Wine 用注册表 + 日志，flatpak 用 `--dry-run`。每一步都有可证伪的输出。
4. **一次只改一层。** 同时改 portal 路由、环境变量和 desktop 文件，失败后无法归因。

## 跨主题的硬规则

- **不要全局设 `GDK_BACKEND=wayland`。** 它会让 screencast portal 失效；让 GTK 应用自行选择。
- **XDG desktop 覆盖优先于改系统包。** `~/.local/share/applications/<app>.desktop` 覆盖系统同名文件，是用户级、可回滚的修复位。
- **Guix 上的脚本 shebang 用 `#!/usr/bin/env bash`**，没有 `/bin/bash`；handler 里不要 `exec ... &`。
- **sudo 边界：** 调试只跑用户态命令；需要 root 的步骤做成幂等脚本交给用户执行，脚本分步打印，失败可贴回输出。
- **删文件用 `trash-put`。** 本机 `rm` 被 hook 冻结，命令文本里的 `rm` 片段也可能被拦。
- **验证 GUI 行为必须看真实像素。** 进程活着、日志干净都不等于窗口出现；无头环境用 Xvfb 只能证伪启动崩溃，不能证明界面可用。

## References

- `references/distrobox.md` — host-spawn 的 `-env` 白名单与 `/run/host` 路径重写，已验证的 `sh -c` 修法；`references/distrobox/` 有探针脚本与 host-spawn 说明。
- `references/portals.md` — portal 架构、GTK 1.15 移除 OpenURI、最小 backend 实现、niri 下 ScreenCast/Screenshot 路由与三处同步。
- `references/electron-ime.md` — fcitx5 环境变量、Electron 版本差异、XDG desktop 覆盖 flags。
- `references/wine.md` — 正向/反向两条链路、DBus 地址不匹配、Wine 二进制匹配、handler 三步注册；`references/wine/` 有实例记录与 launcher 模板。
- `references/electron-fhs.md` — `guix shell --container --emulate-fhs`、GPU SIGILL、WAYLAND_DISPLAY、dbus machine-id、Hermes remote gateway；`references/electron-fhs/` 有 manifest、launcher 与无头验证脚本。
- `references/flatpak.md` — 半截更新、`.commitpartial`、ostree 坏引用扫描、repair 的正确预期。
- `references/wayland-automation.md` — cua-driver 的 mcp/serve 两条通道、Wayland 开关、输入注入与嵌套合成器陷阱；`references/wayland-automation/cua-channels.md` 是会话实录。
