<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# niri-session-launch — 图形会话登录器、at-spi 清理与会话闸门监视进程

`files/scripts/niri-session-launch`、`files/scripts/graphical-session-watch` · 不部署，经 gexp 以 store 路径引用 · greetd 的 `initial-session-command`；`graphical-session` Shepherd 服务

## 会话环境模型

静态变量只在 `lib/home/environment.scm` 声明，经 `~/.profile`（Guix Home 生成的 `setup-environment`）进入会话根、Shepherd 守护进程与登录 shell；greetd 的 `source_profile` 默认开启，所以合成器启动时已经带着这一份。合成器启动后才知道的变量（`WAYLAND_DISPLAY`、`DISPLAY`、`NIRI_SOCKET`、`XDG_CURRENT_DESKTOP`、`XDG_SESSION_TYPE`、`DBUS_SESSION_BUS_ADDRESS`）由 niri 配置里唯一一条 `spawn-sh-at-startup "herd set-environment graphical-session …"` 交给 Shepherd。niri `--session` 自己在启动时执行 `dbus-update-activation-environment` 导出显示变量（`WAYLAND_DISPLAY`、`DISPLAY`、`XDG_CURRENT_DESKTOP`、`XDG_SESSION_TYPE`、`NIRI_SOCKET`），不包含 `DBUS_SESSION_BUS_ADDRESS`（会话总线在激活时自动注入），因此 `config.kdl` 不再手工 spawn 该命令。依赖 `graphical-session` 的服务用 `session-start` 在启动时读 Shepherd 的进程环境。

`graphical-session` 是闸门：start 发现 Shepherd 环境里没有 `WAYLAND_DISPLAY` 就立即失败，所以守护进程启动时依赖它的服务不会进入运行态；交接动作把变量写进守护进程环境后，启动闸门，再按 requirement 链找出直接或间接依赖闸门、已启用且未运行的服务逐个启动，`auto-start? #f` 的手动服务（`lib/home/session.scm` 的 `%graphical-session-manual`，目前是 `kdeconnect`）除外。合成器退出时监视进程停掉闸门，依赖服务随之停止，下一次交接再以新环境启动。

所有桌面自启动都走 Shepherd，niri 配置不承载拉起软件的职责：`lib/home/desktop.scm` 里，`xdg-autostart`（one-shot，`dex -a`）读取 `~/.config/autostart` 与 profile/系统 XDG autostart 目录拉起 FlClash、magpie、fcitx5、kdeconnectd、nm-applet 等；`oo7-daemon` 由 `files/scripts/oo7-daemon-start` 启动并由 secrets 解锁（见 [oo7-daemon.md](oo7-daemon.md)）；`nosd-portal` 常驻 `nosd-helpers portal run`；`clipsync`、`mpris-proxy`、`poweralertd` 等同理。`dotfiles/immutable/desktop/.config/niri/config.kdl` 只保留上述环境握手行。

闸门的 start 不等待交接：Shepherd 取消不了阻塞中的 start，服务被重新注册（`herd load root`）时只会「尝试终止控制器」，旧的 start 照样跑完，拉起的进程不再受任何服务对象跟踪。登录流程里因此不出现 `herd load root`，交接动作只用到 `(shepherd service)` 导出的 `for-each-service`、`service-requirement`、`service-canonical-name`、`service-enabled?`、`service-running?` 与 `start-service`。`flatpak-profile-install` 与 `adhoc-services` 两个 one-shot 的 requirement 为空，只在 shepherd 启动与配置重载时运行，登出再登录不会重跑；`xdg-autostart` 依赖 `graphical-session`，每次图形会话交接都会运行一次。

## niri-session-launch

`guile --no-auto-compile niri-session-launch <herd> <niri> <dbus-run-session>`，三个路径由 `lib/system/desktop.scm` 的跳板以 store 路径传入。

1. 清理旧 at-spi 会话进程：扫描 `/proc`，对同 UID、argv0 以 `/libexec/at-spi-bus-launcher` 或 `/libexec/at-spi2-registryd` 结尾的进程，以及命令行含 `at-spi2/accessibility.conf` 的 `/bin/dbus-daemon`，发送 `SIGTERM`。`dbus` 服务跨登出存活时，旧会话的 at-spi 总线与注册表会继续持有 `org.a11y.Bus`，新会话的辅助技术客户端仍连到带旧 `WAYLAND_DISPLAY`/`DISPLAY` 的进程；清掉后首次访问 `org.a11y.Bus` 会以当前会话环境重建。只匹配 argv0（at-spi 的 `dbus-daemon` 另需命令行含 `at-spi2/accessibility.conf`），不会误杀会话总线。
2. `herd start dbus`：Shepherd 未运行时直接失败，去向由随后的轮询决定；与守护进程启动期自己的 `start-in-the-background` 并发时只会有一个 dbus-daemon。
3. 轮询 `$XDG_RUNTIME_DIR/bus` 直到可连接，至多 15 次、每次 1 秒。首轮失败先 `herd restart dbus`（dbus 服务跨登出仍在运行，但 runtime 目录被清后旧 socket 已失效，`start` 是 no-op），再轮询一轮；仍失败则向 stderr 告警并 exec `dbus-run-session niri --session`，退回每次登录一条的私有总线。
4. `exec niri --session`：niri 顶替登录器成为 greetd 的直接子进程，信号与退出码路径和会话命令直接写 niri 时一致。

## graphical-session-watch

`guile --no-auto-compile graphical-session-watch <wayland-socket> <herd>`，由 `graphical-session` 的 start 在交接后拉起，是该服务的进程。

每 2 秒连接一次合成器的 Wayland socket，连续 3 次连不上就执行 `herd stop graphical-session`，失败则重试：监视进程自行退出只会把闸门置为「已禁用」，显式 stop 才会连带停掉依赖服务并把闸门置为「已停止」。受跟踪的监视进程会在这次 stop 期间被杀，命令返回即说明本进程是失去跟踪的多余副本，直接退出。闸门的 stop 顺带清掉 Shepherd 环境里的 `WAYLAND_DISPLAY`、`DISPLAY`、`NIRI_SOCKET`、`XDG_CURRENT_DESKTOP`、`XDG_SESSION_TYPE`，下一次交接前闸门的 start 一律失败。

## 已知取舍

- `PATH` 写成 `$PATH:$HOME/.local/bin`，`setup-environment` 每被 source 一次就追加一段；登录 fish 的 `fenv source ~/.profile` 再追加一次，嵌套登录 shell 继续追加。功能无害，不去重。
- `dbus` 服务跨登出存续，D-Bus 激活的图形服务（portal、fcitx5、gvfsd 等）可能带旧显示变量留到下一次登录；niri 交接只刷新 Shepherd 管理的服务，登录器在启动前清理 at-spi 旧进程。
- `dbus` 服务的 socket 在 runtime 目录被清后失效时，登录器经 `herd restart dbus` 重建；Shepherd 守护进程本身跨登出存活，其环境中的 `DBUS_SESSION_BUS_ADDRESS` 不随会话变化。

## 排障

- `herd status graphical-session` 为「已停止（失败中）」，Shepherd 日志有「未收到合成器交接的环境」：合成器没有执行交接，核对 niri 配置里的交接行。
- 登出再登录后某个依赖图形会话的服务没有起来：交接动作只启动已启用的服务，`herd status <服务>` 显示「已被禁用」时先 `herd enable <服务>`，再执行一次交接动作 `herd set-environment graphical-session WAYLAND_DISPLAY=$WAYLAND_DISPLAY`。
- 登录后 TTY 里没有会话总线：`/var/log/greetd-<vt>.log` 出现「会话总线未就绪」即已回退私有总线，查 `herd status dbus` 与 `$XDG_RUNTIME_DIR/bus`。
