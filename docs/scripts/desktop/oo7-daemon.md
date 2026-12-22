<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# oo7-daemon-start — Secret Service 启动与钥匙环自动解锁

`files/scripts/oo7-daemon-start` · 不部署，经 gexp 以 store 路径引用 · `oo7-daemon` Shepherd 服务（`lib/home/desktop.scm`）的主进程

## 用法

```bash
guile --no-auto-compile oo7-daemon-start <oo7-daemon> <dbus-send>
```

两个路径由 `lib/home/desktop.scm` 的服务定义以 store 路径传入。脚本把 `oo7-daemon --login` 作为自己的子进程常驻监督：Shepherd 用 `make-kill-destructor` 停止服务时杀整个进程组（服务进程经 `setsid` 自成一组），脚本与 daemon 同组一起退出；daemon 异常退出时脚本以同一退出码结束，由 Shepherd 的 `respawn? #t` 重启。

## 实现与约束

1. **接管总线名**：通过 `dbus-send` 查 `org.freedesktop.secrets` 的当前持有者 PID，若存在且不是自己，先 `SIGTERM`，最多等 1 秒，仍存活则 `SIGKILL` 再等至多 1 秒。D-Bus 激活或上一次会话遗留的实例不带 `--login`，无法解锁钥匙环，必须先让位。
2. **取密码**：调用 `~/.local/bin/secrets get oo7-keyring OO7_KEYRING_PASSWORD`，输出为空时退回 `secrets show oo7-keyring`（裸密码条目）。`secrets` 不存在或失败时得到空字符串，daemon 以未解锁状态启动。
3. **喂密码**：有密码时创建匿名管道，把密码按 UTF-8 字节写入后关闭写端，`primitive-fork` 出的子进程把读端 `dup2` 到 stdin 并 `execl` `oo7-daemon --login`。密码只经过内存与管道，不进命令行、不落盘；daemon 在 stdin 非终端时把整个 stdin 当密码（`read_to_end`），因此不追加换行。
4. **启动回退**：如果带密码的 `--login` 在启动期退出，脚本重新启动一次不带 `--login` 的 daemon，使 Secret Service 保持锁定且可用，再执行弹窗兜底。空密码由 daemon 按未提供登录密码处理。
5. **等待解锁**：每 0.5 秒查询 `/org/freedesktop/secrets/collection/login` 的 `Locked` 属性，最多 30 次（15 秒），观察到 `boolean false` 即认为解锁完成。
6. **弹窗兜底**：15 秒内未解锁且 daemon 仍存活时，每 0.5 秒检查 `org.gnome.keyring.SystemPrompter` 是否被占有，最多 60 次（30 秒）。就绪后按 `ReadAlias("default")` 查当前默认集合（查不到用 `/org/freedesktop/secrets/collection/login`），集合仍锁定则调用 `Unlock` 并触发返回的 Prompt，交给 nosDshell 的 SystemPrompter 弹窗。
7. **常驻监督**：等待循环用 `waitpid` 加 `WNOHANG` 检查子进程，daemon 提前退出即结束脚本；之后阻塞在 `waitpid` 上直到子进程退出，并以子进程的退出码退出。意外退出会由 Shepherd 的 `respawn? #t` 重启，服务停止时进程组随服务一起结束。`oo7-daemon` 正常退出（包括收到 SIGTERM 后的退出）不触发 respawn，所以登出不会把它无意义地重新拉起。

所有 `dbus-send` 与 `secrets` 调用的 stderr 丢弃到 `/dev/null`，避免 `age` 的量子警告与查询失败刷进 `~/.local/state/shepherd/oo7-daemon.log`。

## 排障

- `herd status oo7-daemon` 显示失败：看 `~/.local/state/shepherd/oo7-daemon.log`；`secrets get oo7-keyring OO7_KEYRING_PASSWORD` 与 `secrets show oo7-keyring` 应至少一个输出非空。
- `org.freedesktop.secrets` 仍被无 `--login` 的进程持有：先 `herd restart oo7-daemon`，脚本会接管；手动排查用 `dbus-send --session --print-reply --dest=org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.GetConnectionUnixProcessID string:org.freedesktop.secrets`。若常驻监督只能以退出码 0 收尾，用 `herd start oo7-daemon` 重新接管。
- 解锁失败后弹出密码框：daemon 已启动但密码不对或缺失，核对 `secrets` 条目内容。
