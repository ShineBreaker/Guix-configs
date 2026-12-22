
# Guix 配置维护与排障

本 skill 只写通用机制，不绑定具体仓库。示例里的 `/path/to/config` 换成你的配置仓库，部署命令按你用的封装调整。

## 1. 改了配置却不生效

Guix Home 的 dotfile 有两套部署，先确认文件属于哪套。

| 部署方式                                            | 改源后                                                                                 |
| --------------------------------------------------- | -------------------------------------------------------------------------------------- |
| `home-dotfiles-service-type`（通常 `layout 'stow`） | 文件复制进 `/gnu/store` 只读副本，再软链到 `$HOME`。必须重跑 `guix home reconfigure`。 |
| GNU Stow 直链                                       | 单文件软链到 `$HOME`，保存即生效。                                                     |

验证三步：

```bash
# 1. 改源
# 2. 重新部署 Home
guix home reconfigure /path/to/home.scm
# 3. 核对部署位
readlink ~/.config/<app>/<file>
md5sum <源文件> ~/.config/<app>/<file>
```

只重启服务不够。进程读的是 `~/.config` 下的软链，软链没换，读到的还是旧副本。

反方向同理：直接删 `~/.config` 下的文件，下次重跑 Home 会从 store 副本链回来。要删就从仓库源删。

## 2. shepherd 服务排查

### 先从 service 视角看

不要手动执行 service 的启动命令。它绕开 service 上下文，改坏的是用户环境，而且下次 hered 重启会覆盖。

四步取证：

```bash
# 1. 状态与缓存的 PID
herd status <service>
# 2. 进程是否真活着
cat /proc/<pid>/cmdline
ls -la /proc/<pid>/cwd
# 3. 完整 service 历史（含 on-change gexp 报错）
grep "<service-keyword>" /var/log/messages
# 4. 修根因后重启服务
herd restart <service>
```

### cached PID 不可信

`make-forkexec-constructor` 不 wait 子进程。子进程死后 shepherd 仍缓存旧 PID。真相只在日志与 `/proc/<pid>` 里。

### 服务 environment 必须在 start 时求值

把 `#:start` 写成 `(lambda args ((make-forkexec-constructor ... (environ)) args))`，不要直接给 `(make-forkexec-constructor ...)` 的求值结果。

直接给求值结果时，`(environ)` 在加载配置时就被固化成快照。登录瞬间图形会话变量还没就绪，`DISPLAY`、`WAYLAND_DISPLAY`、`DBUS_SESSION_BUS_ADDRESS` 全部缺失。`herd set-environment` 改的是 shepherd 进程环境，回填不了已固化的快照，`herd restart` 也无效。

### 服务命令不要带 `--replace`

`make-forkexec-constructor` 的命令里出现 `--replace`（典型来自上游 daemon 的自踢开关）会形成循环：新进程启动，给前任发 SIGTERM，前任非零退出，`respawn? #t` 判定失败又重启，再次踢自己。日志里 `Received SIGTERM as a planned --replace takeover` 与 `Another instance is already running` 交替出现。从服务定义里删掉该参数。

### 不要用 `pgrep -f` 抓服务 PID

终端工具的整段命令行会出现在 `bash -c` 的 cmdline 里，`pgrep -f "<模式>"` 必然匹配到自己，`kill -9` 会连带杀掉当前会话。按端口抓用 `ss -tlnpH 'sport = :<port>'` 取 `pid=`，按进程名抓用 `pgrep -x <comm>`。

### 多个 home-shepherd 并存

`herd restart` 只作用于当前连接的 daemon。旧 daemon 还活着时，它仍持有旧服务定义。诊断：

```bash
pgrep -af "shepherd-for-home"   # 多个 PID = 并存
ps -o pid,etime,cmd -p $(pgrep -f "shepherd-for-home")
```

清理：SIGTERM 旧 daemon，确认只剩一个，再 `herd restart <service>`。旧服务留下孤儿进程时一并终止。

### 日志是本地化的

shepherd 日志按 locale 输出。grep 英文 `Respawning` 常为空，改 grep 本地化文案（如「正在重启」）或用服务名搜。

## 3. 图形会话的环境变量从哪来

双击 `.desktop` 启动的应用缺环境变量（输入法不弹、Electron 打不了字、Qt 字体不对、代理不生效）时，先问：它启动时谁在喂它环境。

在 Guix 加 niri、greetd 这类非 systemd 启动链里，静态变量和运行期变量分别按各自的 Guix 声明分发。

静态变量（`PATH`、`EDITOR`、XDG 目录、各工具变量）：用户全局变量集中声明在 `lib/home/environment.scm`，具体服务类型可在自己的 Guix Home 声明中添加协议变量；`home-environment-variables-service-type` 生成 `~/.guix-home/setup-environment`，由 `~/.profile` 加载。greetd 的 `source_profile` 默认开启，用 `/bin/sh -c` 执行 `. /etc/profile; . $HOME/.profile; exec <会话命令>`，所以合成器一启动就带着这一份；`on-first-login` 在同一次加载里拉起用户 Shepherd，守护进程拿到的是同一份；TTY/ssh 的登录 fish 经 `fenv source ~/.profile` 继承。它只在登录时求值，改了声明要 `guix home reconfigure` 再登出登入。合成器的 `environment {}`、fish 的 `fish_add_path`、脚本里的 `export PATH=…` 都是重复写入点，只会让不同启动路径下的 `PATH` 不一致。

运行期变量（`WAYLAND_DISPLAY`、`DISPLAY`、`NIRI_SOCKET`、`XDG_CURRENT_DESKTOP`、`XDG_SESSION_TYPE`）合成器启动后才有，经三条路分发：合成器的子进程自动继承；合成器配置里一条 `herd set-environment graphical-session VAR=VAL …` 交给 Shepherd，该动作启动闸门并反向遍历已注册服务的 requirement 链启动图形依赖；niri `--session` 自己在启动时执行 `dbus-update-activation-environment`，把显示变量交给 D-Bus 激活环境（`config.kdl` 不再手工 spawn 该命令，`DBUS_SESSION_BUS_ADDRESS` 由会话总线在激活时自动注入）。

Shepherd 侧三条规则：

- `graphical-session` 闸门只在收到交接后才能启动：守护进程启动时它因缺少 `WAYLAND_DISPLAY` 立即启动失败，依赖它的服务不会提前启动；交接动作写入环境并启动闸门，Shepherd 再按 requirement 链启动依赖服务，`auto-start? #f` 的 `kdeconnect` 保持手动启动；合成器退出时监视进程停掉闸门，依赖服务随之停止，stop 清掉五个运行期变量。闸门的 start 不得改成等待交接，原因见 `docs/scripts/desktop/niri-session-launch.md`。
- 依赖图形会话的服务用 `session-start` 包装，即 `#~(lambda args ((make-forkexec-constructor … #:environment-variables (environ)) args))`，环境在服务 start 时求值。
- 不依赖图形会话的服务不传 `#:environment-variables`，继承守护进程启动时的环境。

`~/.config/environment.d/*.conf` 需要 systemd 的用户会话管理器，Guix 上不生效；`systemctl --user show-environment` 同理查不到东西；elogind 没有 `SetEnvironment` / `UpdateEnvironment`，会话建立后无法再经 login1 推变量。

### 排查

```bash
tr '\0' '\n' < /proc/$(pgrep -x <comm>)/environ | command grep -E '^(PATH|WAYLAND_DISPLAY|DBUS_SESSION_BUS_ADDRESS)='
herd status graphical-session
```

改完重跑 `guix home reconfigure`，再重启整个图形会话。多数合成器不支持热重载主配置。

### 常见变量

| 类别       | 变量                                                                                 | 症状                                       |
| ---------- | ------------------------------------------------------------------------------------ | ------------------------------------------ |
| 输入法     | `GTK_IM_MODULE` / `QT_IM_MODULE` / `XMODIFIERS` / `SDL_IM_MODULE` / `GLFW_IM_MODULE` | Electron、Qt、SDL、GLFW 应用打不了中文     |
| Wayland    | `WAYLAND_DISPLAY` / `XDG_RUNTIME_DIR`                                                | 应用找不到 wayland socket，退回 X11 或黑屏 |
| 显示       | `DISPLAY` / `XDG_SESSION_TYPE`                                                       | XWayland 回落、会话类型识别错误            |
| 桌面       | `XDG_CURRENT_DESKTOP`                                                                | portal 集成失效                            |
| Locale     | `LANG` / `LC_ALL` / `LANGUAGE`                                                       | 界面乱码                                   |
| 代理       | `http_proxy` / `https_proxy` / `HTTP_PROXY` / `HTTPS_PROXY`                          | Electron、Qt 应用不走终端代理              |
| 光标与字体 | `XCURSOR_PATH` / `FONTCONFIG_PATH` / `QT_QPA_FONTDIR`                                | 主题或字体 fallback                        |

### XCURSOR_PATH 是整体替换

`XCURSOR_PATH` 被赋值时替换掉 xcursor 的内置搜索路径，不是追加。写成 `("XCURSOR_PATH" . "$XDG_DATA_HOME/icons")` 会让搜索范围只剩一个目录，Guix profile 里的光标主题找不到，光标退回默认。

正确写法保留父环境路径：

```scheme
("XCURSOR_PATH" . "$XCURSOR_PATH:$XDG_DATA_HOME/icons")
```

诊断探针：

```c
#include <X11/Xcursor/Xcursor.h>
#include <stdio.h>
#include <stdlib.h>
int main(void) {
  printf("env = %s\n", getenv("XCURSOR_PATH") ? getenv("XCURSOR_PATH") : "(unset)");
  printf("path = %s\n", XcursorLibraryPath());
  return 0;
}
```

```bash
guix shell libx11 libxcursor gcc -- gcc probe.c -lXcursor -o probe
env XCURSOR_PATH=$HOME/.local/share/icons ./probe
env -u XCURSOR_PATH ./probe
```

### Flatpak 应用的字体缓存会陈旧

宿主机没有 `/usr/share/fonts`，flatpak 用 `font-dirs.xml` 的 `remap-dir` 把 `/run/current-system/profile/share/fonts` 挂成沙箱内的 `/run/host/fonts`。该挂载点的目录 mtime 恒为 1970，fontconfig 只按“目录 mtime + 条目数”判定应用私有缓存是否有效，因此宿主机换字体包后，`~/.var/app/<id>/cache/fontconfig` 里指向旧 store 路径的条目一直有效。

症状：单个 flatpak 应用内中文全是豆腐块、拉丁文正常；沙箱内 `fc-list` 列出的 CJK 字体全是宿主机上已不存在的旧路径（旧 `Sarasa-*.ttc`）。

```bash
# 取证：列出缓存里指向已消失文件的字体
flatpak run --command=sh com.tencent.WeChat -c 'fc-list | cut -d: -f1 | sort -u | while read f; do [ -e "$f" ] || echo "MISSING $f"; done'
# 修复：停应用，删私有字体缓存，再启动（对其他 flatpak 应用可一次全清）
flatpak kill com.tencent.WeChat
rm -rf ~/.var/app/com.tencent.WeChat/cache/fontconfig
```

下次启动时按当前 profile 重建缓存。清空 `~/.var/app/*/cache/fontconfig` 只会让应用多花一次扫描时间，不影响任何配置或数据。

## 4. XDG 与环境变量的注入分层

静态变量只有一个来源，运行期变量按进程类各有一条分发路径；下表按进程类列出该看哪里。

| 层次               | 机制                                                            | 用途                            |
| ------------------ | --------------------------------------------------------------- | ------------------------------- |
| 用户 session       | `home-environment-variables-service-type`                       | `PATH`、`JAVA_HOME`、XDG 基础目录、`EDITOR` |
| 会话总线           | `home-dbus-service-type`                                        | 固定地址的 `DBUS_SESSION_BUS_ADDRESS` |
| 图形会话服务       | `graphical-session` 闸门加 `herd set-environment`               | `WAYLAND_DISPLAY` 等合成器运行期变量 |
| GUI 应用           | 合成器子进程继承，加 `dbus-update-activation-environment`       | 输入法、Wayland、桌面集成       |
| Portal 路由        | `xdg-desktop-portal` 的 `portals.conf`                          | 截图、文件选择器、通知后端      |
| 系统服务           | `#:environment-variables`                                       | 服务进程自身的环境              |
| 定时器与 gexp 脚本 | gexp 里 `setenv`                                                | 运行时补变量                    |

### 用户 session 变量

```scheme
(define %xdg-env
  '(("HISTFILE" . "$XDG_STATE_HOME/bash/history")
    ("CARGO_HOME" . "$XDG_DATA_HOME/cargo")
    ("NPM_CONFIG_USERCONFIG" . "$XDG_CONFIG_HOME/npm/npmrc")
    ("PYTHON_HISTORY" . "$XDG_STATE_HOME/python/history")))

(simple-service 'xdg-env home-environment-variables-service-type %xdg-env)
```

加一项后重跑 `guix home reconfigure`，再登出登入才进入会话根与 Shepherd 守护进程。

### 图形会话闸门

`lib/home/session.scm` 提供 `graphical-session` 与它的别名 `wayland-display`、`x11-display`：闸门只有在收到合成器交接的环境后才能启动，依赖它的服务用 `session-start` 包装。合成器配置里必须有交接行，`herd set-environment` 动作写入环境后启动闸门与依赖它的已启用服务（`auto-start? #f` 的 `kdeconnect` 除外）：

```kdl
spawn-sh-at-startup "herd set-environment graphical-session WAYLAND_DISPLAY=$WAYLAND_DISPLAY DISPLAY=$DISPLAY XDG_SESSION_TYPE=$XDG_SESSION_TYPE XDG_CURRENT_DESKTOP=$XDG_CURRENT_DESKTOP NIRI_SOCKET=$NIRI_SOCKET DBUS_SESSION_BUS_ADDRESS=$DBUS_SESSION_BUS_ADDRESS"
```

这是 niri 配置里唯一的 `spawn-sh-at-startup`：图形会话应用由 `lib/home/desktop.scm` 的 Shepherd 服务管理，Fcitx5 由 `home-fcitx5-service-type` 管理，依赖图形会话的服务由交接动作反向遍历 requirement 链后启动。

缺少交接时闸门启动失败（`herd status graphical-session` 显示「已停止（失败中）」），依赖图形会话的服务不会启动；portal 的 ScreenCast 与 Screenshot 接口和 flatpak 应用的截图、文件选择器依赖被激活的服务拿到显示变量，同样受影响。

### Portal 后端

`portals.conf` 里的实现 ID 必须与已安装的 portal 包对应：

| 包                         | 实现 ID |
| -------------------------- | ------- |
| `xdg-desktop-portal-gnome` | `gnome` |
| `xdg-desktop-portal-gtk`   | `gtk`   |
| `xdg-desktop-portal-wlr`   | `wlr`   |

改了 `portals.conf` 要同时确认包在 profile 里，否则该后端不存在，portal 静默回落。

### 服务与脚本

系统服务用 `#:environment-variables`，只影响该服务进程。gexp 生成的定时器或脚本在文件里 `setenv`，作用范围是脚本自身。

### daemon 配置用绝对路径

shepherd 起的 daemon 在启动时 `$HOME` 未必是用户家目录。配置里写 `~/.guix-home/profile/bin/<tool>` 这类相对路径会展开失败，daemon 退回内置默认值或直接报错。

用 `$$bin/<tool>$$` 之类的构建期路径注入，写成 `/gnu/store/...` 绝对路径。验证：

```bash
gpgconf --check-programs   # 看实际解析到的 pinentry 路径
```

## 5. GNU Stow 与 Guix Home 两轨

同一份仓库可以同时用两种部署：

| 模型      | 链路                                             | 改源后                       |
| --------- | ------------------------------------------------ | ---------------------------- |
| Guix Home | 源复制到 `/gnu/store` 只读副本，再软链到 `$HOME` | 必须 `guix home reconfigure` |
| GNU Stow  | 源直接软链到 `$HOME`                             | 立即生效                     |

GNU Stow 适合高频手改、需要 git 备份的配置。常用命令：

```bash
stow -d /path/to/dotfiles -t "$HOME" <pkg>            # 部署
stow -d /path/to/dotfiles -t "$HOME" --restow <pkg>   # 重建链接
stow -d /path/to/dotfiles -t "$HOME" --delete <pkg>   # 撤销
```

### 陷阱

- 不要让两套部署指向同一文件。Guix Home 的软链与 Stow 的软链会互相覆盖。
- 应用会把配置原子写成实体文件（临时文件加 rename），stow 的软链因此断掉。重新部署前先用 `md5sum` 比对仓库源与部署位，以较新者为准：仓库新就重建链接，部署位新就先把内容拷回源。
- `stow` 遇到一个实体文件冲突就中止整个包，已经处理的文件不会回补。先跑 dry run 预览，或逐文件检查部署位是链接、实体还是缺失。
- 删 `$HOME` 下的原文件不要用 `rm`。安全做法是拷到源，再把原文件移到临时目录，部署成功后再清理。

## 6. 用户态 daemon 的兜底配置

用户态 daemon（wireplumber、swayidle、gammastep 等）行为不符合预期，而 Guix 的系统配置没有对应开关时，需要在 `~/.config/<daemon>/` 注入用户态配置。前提是 daemon 会读这个目录，多数 daemon 默认只读系统目录。

### 先分类再动手

| 根因                      | 表现                           | 兜底                                  |
| ------------------------- | ------------------------------ | ------------------------------------- |
| daemon 的自动行为被误触发 | 某条件触发后状态被改并持久化   | 配置层关掉该行为                      |
| 状态恢复把错误状态读回来  | 状态文件里的旧值反复回放       | 行为层 hook 强制覆盖                  |
| 启动顺序                  | 服务比 daemon 先起，配置没读到 | 行为层加 ready hook                   |
| 上游 bug                  | 无解                           | 接受现状，写 workaround，不跟上游硬碰 |

### 配置层加行为层

wireplumber 的例子：配置层在 `~/.config/wireplumber/wireplumber.conf.d/` 关掉 automute，行为层在 `~/.config/wireplumber/scripts/40-alsa/` 放 Lua 脚本，监听 `node-state-changed`，把 ALSA sink 的 mute 写回 false。

目录名里的数字控制加载顺序，`40-` 先于上游的 `50-` 注册，才能抢到 hook 时机。配置层负责关掉默认行为，行为层负责兜底纠正，两者缺一不可。

### 防覆盖

用户态配置的源文件放在仓库里，再用第二套部署方式落到 `~/.config`。只改部署位不改源，下次部署会被覆盖。验证方式同第 1 节。

## 7. 常见误判

- **Electron 应用输入法失效**：先确认 `GTK_IM_MODULE` 等变量进了应用环境，再对 Electron 版本查 flag 差异。不同 Electron 版本读的变量不同，部分版本需要 `--enable-wayland-ime`。
- **portal 功能静默失败**：先看 `XDG_SESSION_TYPE` 与 `portals.conf`，再查后端包是否安装。
- **改了 dotfile 没生效**：先判断属于哪套部署，再确认部署位软链指向哪个 store 副本。
- **服务重启后仍用旧配置**：shepherd 的 environment 在加载时固化，改定义后要重启服务，不是重跑 `guix home reconfigure` 就够。

## 延伸阅读

- `references/electron-wayland-ime-debug.md`：Electron 应用在 Wayland 下输入法失效的完整诊断，含 flag 与版本对照。
- `references/gpg-agent-pinentry-absolute-store-path.md`：daemon 配置必须用绝对路径的取证与修复。
- `references/xdg-dot-dir-migration.md`：把家目录点目录迁到 XDG 目录的流程。
