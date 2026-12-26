---
name: guix-maintenance
description: "Guix System / Guix Home 的配置维护与排障：改了配置不生效、shepherd 服务不响应、图形会话缺环境变量、portal/XDG 注入、Stow 与 Home 两轨部署、reconfigure 卡死、substitute 代理假象、profile PATH 漂移。触发：改 Guix 配置 / herd 排障 / GUI 应用缺环境变量 / dotfile 部署异常 / reconfigure 或 substitute 卡住——任一出现即调用。"
---

# Guix 配置维护与排障

两个入口先分开：**配置改了没生效**（部署/环境问题）与**命令卡死/服务不响应**（shepherd/网络问题）。前者查部署层，后者查控制面；不要用重启系统解决前者，也不要用改配置解决后者。

## 分诊

| 现象 | 先查 | 读 |
| --- | --- | --- |
| 改了 dotfile / 包列表 / 服务定义，行为没变 | 文件属于哪套部署、store 副本是否换了 | `references/config-maintenance.md` §1、§5 |
| `herd status/restart` 不响应、服务缓存旧 PID、env 不更新 | 服务定义与 `/proc`、shepherd 日志 | `references/config-maintenance.md` §2 |
| 双击启动的 GUI 应用缺输入法/代理/字体/Wayland 变量 | 变量由哪一层注入 | `references/config-maintenance.md` §3–§4 |
| portal 截图、文件选择器、通知静默失败 | `XDG_SESSION_TYPE`、`portals.conf`、后端包 | `references/config-maintenance.md` §4 |
| `guix system reconfigure` 长时间无进展、`herd` 挂起 | shepherd 死锁 vs substitute 代理 | `references/system-debugging.md` |
| 重建后命令 `not found`、PATH 指向旧 profile | profile 漂移 | `references/system-debugging.md` |

## 硬规则

1. **改源，不改部署位。** Guix Home 的 `~/.config` 是 store 只读副本的软链，改它不持久；要先判断 immutable 还是 Stow 直链。验证用 `readlink` + `md5sum`，不要只重启服务。
2. **服务环境在 start 时求值。** 依赖图形会话的服务必须写成 `(session-start #~(make-forkexec-constructor ... #:environment-variables (environ)))`；顶层写 `(environ)` 是服务文件加载时的快照，合成器启动后交接的 `DISPLAY` / `WAYLAND_DISPLAY` 全部缺失，`herd restart` 也救不回来。
3. **不要用 `pgrep -f` 抓服务 PID。** 终端命令自身会命中模式；按端口 `ss -tlnpH` 或 `pgrep -x`。
4. **cached PID 不可信。** `make-forkexec-constructor` 不 wait 子进程；服务是否活着看 `/proc/<pid>` 与日志。
5. **多 home-shepherd 并存时先清理。** `herd restart` 只作用于当前连接的 daemon；残留 daemon 仍持有原定义。
6. **daemon 配置用绝对 store 路径。** `$HOME` 在 shepherd 启动时未必是用户家目录。
7. **不连续重试卡死的 reconfigure。** 先取证（`time herd status root`、日志、daemon 环境），区分死锁与代理假象；死锁的恢复是重启系统，不是反复重建。
8. **sudo 边界。** `reconfigure`/`rebuild` 由用户执行；agent 只跑配置预检（`python3 tools/check-scheme-comments.py`、`./apply.scm --print reconfigure`、`guix time-machine -C channel.lock -- system build config.scm -d`）与 `guix-center home` 等无 sudo 步骤。

## 图形会话变量

分两类。静态变量只在 `lib/home/environment.scm` 声明：greetd 的 `source_profile` 默认开启，会话根经 `~/.profile` 带着同一份，Shepherd 守护进程（`on-first-login`）与登录 shell 也是这一份，`reconfigure` 后要登出登入才刷新。合成器启动后才知道的变量（`WAYLAND_DISPLAY`、`DISPLAY`、`NIRI_SOCKET`、`XDG_CURRENT_DESKTOP`、`XDG_SESSION_TYPE`）由 niri 配置里的一条 `herd set-environment graphical-session …` 交给 Shepherd 的 `graphical-session` 闸门（动作启动闸门并反向遍历已注册服务的 requirement 链启动图形依赖，协议见 `docs/scripts/desktop/niri-session-launch.md`），niri `--session` 自己会把显示变量交给 D-Bus 激活环境，不再手工 spawn `dbus-update-activation-environment`。fish、合成器配置与脚本都不要再各自追加 `PATH`；`~/.config/environment.d/*.conf` 在 Guix 上不生效。改完要重启整个图形会话（多数合成器不支持热重载主配置）。

## 延伸

- 通用 Guix（频道、文件系统、GPU、LUKS、ISO、Home 概念）与 verified foot-guns：仓库内的 `guix-skills` submodule（`.agents/skills/guix-skills/`）。
- 写 Guix 包定义（`guix build -f`、GTK/Python 适配）：`guix-package-authoring`。

## References

- `references/config-maintenance.md` — 配置不生效四步验证、shepherd 取证、图形会话变量注入分层、XDG、Stow/Home 两轨与用户态 daemon 兜底。
- `references/system-debugging.md` — shepherd 死锁与 substitute 代理假象的区分、取证命令、恢复顺序、profile PATH 漂移。
- `references/electron-wayland-ime-debug.md` — Wayland 下 Electron 输入法失效的完整诊断与 flag/版本对照。
- `references/gpg-agent-pinentry-absolute-store-path.md` — daemon 配置必须用绝对路径的取证与修复。
- `references/xdg-dot-dir-migration.md` — 家目录点目录迁到 XDG 目录的流程。
