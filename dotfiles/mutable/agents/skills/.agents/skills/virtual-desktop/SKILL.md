---
name: virtual-desktop
description: 临时虚拟桌面（Xvfb + cua-driver）的起、用、关全流程。任何需要图形界面操作、GUI 截图、桌面应用或网页渲染验证、浏览器自动化可视化、看界面效果的任务，必须先用本 skill 在隔离的临时 X11 桌面完成；用户电脑未经明确许可严禁直接操控，仅用户明说「在桌面上打开」才在真实桌面展示；禁止以「桌面不可操控」为由放弃或终止任务，必须改用虚拟桌面继续。
---

# 临时虚拟桌面

本机真实桌面是 niri Wayland（`WAYLAND_DISPLAY=wayland-1`、`DISPLAY=:0`）。图形化任务一律在临时 Xvfb 桌面上做，完成后立即关闭。

## 铁则

- **图形化任务一律在临时虚拟桌面做**：起 Xvfb、起独立 cua-driver daemon、截图/操作都走这个 daemon，绝不直接用真实桌面；不得以「桌面不可操控」为由放弃或终止任务，必须改用虚拟桌面继续。
- **任务结束必须关闭**：kill daemon 与 Xvfb、删本 skill 建的 socket/临时文件与隔离 runtime，不留僵尸进程、不留锁文件。
- **私有 D-Bus 会话必须配独立 `XDG_RUNTIME_DIR`**：虚拟桌面里凡会启动 `dbus-run-session`、嵌套合成器或自带私有总线/portal 的测试（Electron/Chromium、Flatpak、桌面壳等），一律给一套独立 runtime（见「隔离私有 D-Bus / portal」）；禁止用宿主 `/run/user/1000` 起私有总线——否则第二个 `xdg-document-portal` 会接管并卸掉宿主 `/run/user/1000/doc` 的 FUSE 挂载（[flatpak/xdg-desktop-portal#2140](https://github.com/flatpak/xdg-desktop-portal/issues/2140)），宿主的 `flatpak run` 随后报 `bwrap: Can't find source path .../doc/by-app/<app-id>`。
- **Xvfb 只能证伪启动崩溃，不能证明界面可用**（沿用 linux-desktop-integration 口径）。进程活着、日志干净都不算验证通过；必须看 `get_desktop_state` 的真实像素和窗口列表，确认目标窗口确实出现、渲染正确。
- 不装包、不 sudo、不改系统配置；只操作本 skill 自己起的进程。

## 生命周期

以下命令中的 `VD` 指本 skill 目录（`~/.agents/skills/virtual-desktop`）。

### 1. 起

```bash
eval "$("$VD/scripts/start.sh")"          # 默认 1440x900x24
# 或指定分辨率：
eval "$("$VD/scripts/start.sh" 1280x720x24)"
```

`start.sh` 在 stdout 输出可供后续关闭的键：

```
DISPLAY=:97
SOCKET=/tmp/virtual-desktop-97.sock
XVFB_PID=12345
CUA_PID=12346
RESOLUTION=1440x900x24
```

它做四件事：从 `:97` 向下找没有 `/tmp/.X$n-lock` 和 `/tmp/.X11-unix/X$n` 的空闲显示号；用绝对路径的 Xvfb 起屏幕；**清掉 Wayland 环境变量后**起 cua-driver daemon；等 socket 可用才返回。

**最关键的坑**：daemon 若继承真实桌面的 `WAYLAND_DISPLAY=wayland-1` 与 `CUA_DRIVER_RS_ENABLE_WAYLAND=1`，会绕过 Xvfb 截到真实桌面（现象：明明是空 Xvfb，截图却宽 1755px 且出现真实桌面窗口）。启动 daemon 必须明确：

```bash
env -u WAYLAND_DISPLAY -u CUA_DRIVER_RS_ENABLE_WAYLAND DISPLAY=:$n XAUTHORITY= \
  cua-driver serve --socket "$SOCK" --no-overlay
```

`start.sh` 已经包含这一步；手工排查时也要照抄。`XAUTHORITY=` 置空是因为 Xvfb 以 `-ac` 启动、不需要认证文件。

### 2. 用

所有 GUI 程序和 cua-driver 调用都只带临时 `DISPLAY`，不带 Wayland 变量：

```bash
# 探测工具清单 / 参数
env -u WAYLAND_DISPLAY -u CUA_DRIVER_RS_ENABLE_WAYLAND DISPLAY="$DISPLAY" XAUTHORITY= \
  cua-driver --socket "$SOCKET" list-tools

# 截图 + 窗口列表（核心验证手段）
env -u WAYLAND_DISPLAY -u CUA_DRIVER_RS_ENABLE_WAYLAND DISPLAY="$DISPLAY" XAUTHORITY= \
  cua-driver call --socket "$SOCKET" get_desktop_state --screenshot-out-file /tmp/vd-shot.png

# 其它常用工具：list_apps / click / type_text / press_key / scroll ...
env -u WAYLAND_DISPLAY -u CUA_DRIVER_RS_ENABLE_WAYLAND DISPLAY="$DISPLAY" XAUTHORITY= \
  cua-driver call --socket "$SOCKET" list_apps
```

在虚拟桌面里启动 GUI 程序时同样只给 `DISPLAY="$DISPLAY" XAUTHORITY=`，例如冒烟测试用 xterm：

```bash
DISPLAY="$DISPLAY" XAUTHORITY= \
  /gnu/store/snl52w0m1n7sr96s5j6s2gp3kzkbbwdr-xterm-397/bin/xterm &
```

然后再次 `get_desktop_state`，确认截图里出现了窗口、`windows` 列表非空。浏览器自动化、Electron/Flatpak/Wine 的界面验证都照此办理；涉及私有 D-Bus、嵌套合成器或 portal 的测试按下一节的隔离模板运行；真实桌面上的 portal/输入法问题不在这里复现。

#### 隔离私有 D-Bus / portal（强制）

普通 X11 程序只给 `DISPLAY="$DISPLAY" XAUTHORITY=` 即可；但命令一旦会启动 `dbus-run-session`、私有 D-Bus、嵌套合成器，或会拉起 portal 的应用（Electron/Chromium 文件对话框、Flatpak、桌面壳测试等），必须把整套环境放进自己的 runtime，绝不继承宿主的 `/run/user/1000`：

```bash
VD_RUNTIME=$(mktemp -d "/tmp/virtual-desktop-${DISPLAY#:}.runtime.XXXXXX")
chmod 700 "$VD_RUNTIME"
env -u WAYLAND_DISPLAY -u CUA_DRIVER_RS_ENABLE_WAYLAND \
  DISPLAY="$DISPLAY" XAUTHORITY= XDG_RUNTIME_DIR="$VD_RUNTIME" \
  dbus-run-session -- <测试命令>
```

要点：

- `XDG_RUNTIME_DIR="$VD_RUNTIME"` 必须在 `dbus-run-session` 之前给出，让私有总线及它激活的 portal 都只看隔离 runtime；不得出现「私有总线 + `/run/user/1000`」的组合，也不要在宿主会话总线上起一个使用独立 `XDG_RUNTIME_DIR` 的 portal。
- 普通应用直接走宿主会话总线时保持宿主环境不变；要隔离就整套一起隔离。
- 结束先停掉该 runtime 下的测试进程，确认 `$VD_RUNTIME/doc` 已卸载，再 `trash-put "$VD_RUNTIME"`；不要依赖 `stop.sh` 或 `rm` 清理它。
- 跑前跑后可核对宿主 `findmnt /run/user/1000/doc` 仍是 `fuse.portal`；一旦宿主后续 `flatpak run` 报 `bwrap: Can't find source path /run/user/1000/doc/by-app/<app-id>`，就是这套隔离被绕过了。

### 3. 关

```bash
"$VD/scripts/stop.sh" "$DISPLAY" "$SOCKET" "$XVFB_PID" "$CUA_PID"
# 也接受 start.sh 的输出原样透传，或具名参数：
"$VD/scripts/start.sh" | "$VD/scripts/stop.sh"
"$VD/scripts/stop.sh" --display :97 --socket /tmp/virtual-desktop-97.sock \
  --xvfb-pid 12345 --cua-pid 12346
```

`stop.sh` 先 kill cua daemon 再 kill Xvfb（先 TERM 等退出，必要时 KILL），然后清理 socket、`/tmp/.X$n-lock`、`/tmp/.X11-unix/X$n` 和本 skill 的日志。它用 `kill PID` 结束进程、用 `python3 os.unlink` 删单文件：本机 `rm` 受 gate 约束，清理路径不要依赖它，也不要递归删除目录。kill 前会核对 `/proc/<pid>/cmdline`，避免 PID 复用误杀别的进程。

关闭后自检：

```bash
ls -l "$SOCKET" /tmp/.X${DISPLAY#:}-lock 2>&1   # 都应不存在
ps -p "$XVFB_PID","$CUA_PID" -o pid=,args=       # 都应为空
```

## 成果展示

- **默认**：把截图用 `cindy.media` 导入（`{"action":"import_image","path":"<绝对路径>"}`），把返回地址嵌进最终回复。不打断用户，也不要自己弹窗。
- **只有用户明确说「在桌面上打开」**：才用 `xdg-open` 在真实桌面打开图片/页面。这条指令必须是用户显式给出的，不能从「看看效果」推断。

## 故障排查

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| 空 Xvfb 却截到 1755px 宽画面、出现真实桌面窗口 | daemon 继承了 `WAYLAND_DISPLAY` / `CUA_DRIVER_RS_ENABLE_WAYLAND`，走了 Wayland 后端 | 按上面的 `env -u ...` 重启 daemon；`start.sh` 已处理 |
| `daemon is not running` / socket 文件在但连不上 | 上次残留的 stale socket，或 daemon 已退出 | 看 `/tmp/virtual-desktop-<n>-cua.log`；用 `stop.sh` 清理后重新 `start.sh` |
| `Server is already active for display N` / 显示号冲突 | `:N` 被占用（真实 `:0`、`:1`、`:98` 另有用途） | 重新 `start.sh` 自动从 `:97` 向下挑空闲号；不要占用已有显示的锁文件 |
| 截图全黑/全灰、窗口列表为空 | 程序没起来或没连到临时 DISPLAY | 确认启动命令带了 `DISPLAY=:$n XAUTHORITY=`；看两个日志；再看 `get_desktop_state` 的真实像素 |
| Xvfb 进程在但界面不可用 | 只证明了「启动不崩」 | 按铁则继续看像素和窗口列表，不能只看进程存活 |
| 虚拟桌面测试后宿主 `flatpak run` 报 `bwrap: Can't find source path /run/user/1000/doc/by-app/<app-id>`，`findmnt /run/user/1000/doc` 为空 | 虚拟桌面里的私有 D-Bus 会话继承了宿主 `XDG_RUNTIME_DIR`，第二个 `xdg-document-portal` 接管并卸掉了宿主 doc FUSE 挂载 | 按「隔离私有 D-Bus / portal」模板重跑；恢复宿主需终止本 runtime 的 `xdg-document-portal` 后经 D-Bus 激活 `org.freedesktop.portal.Documents` |

## 路径常量（本机已验证）

- Xvfb：`/gnu/store/n8azg5mz2k1zqmmf0m72xqryig3cl8zn-xorg-server-21.1.26/bin/Xvfb`
- xterm（冒烟测试）：`/gnu/store/snl52w0m1n7sr96s5j6s2gp3kzkbbwdr-xterm-397/bin/xterm`
- cua-driver：`~/.guix-home/profile/bin/cua-driver`（0.73.0；`cua-driver call --socket <sock> <tool> '<json>'`，截图加 `--screenshot-out-file <path>`）
- 避免占用的显示号：`:0`（真实 Xwayland）、`:1`、`:98`（其它项目）
