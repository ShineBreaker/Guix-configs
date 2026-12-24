<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# oo7-daemon-start — Secret Service 启动与钥匙环自动解锁

`files/scripts/oo7-daemon-start` · 不部署，经 gexp 以 store 路径引用 · `oo7-daemon` Shepherd 服务（`lib/home/desktop.scm`）的主进程

## 用法

```bash
guile --no-auto-compile oo7-daemon-start <oo7-daemon>
```

`oo7-daemon` 可执行路径由 `lib/home/desktop.scm` 以 store 路径传入。`lib/home/desktop.scm` 同时通过 `home-xdg-data-files-service-type` 在 `~/.local/share/dbus-1/services/org.freedesktop.secrets.service` 覆盖掉包自带的 D-Bus 自动激活项，确保 Shepherd 服务是 `org.freedesktop.secrets` 的唯一启动入口。

## 实现与约束

1. **取密码**：优先调用 `~/.local/bin/secrets get oo7-keyring OO7_KEYRING_PASSWORD`，输出为空时回退到 `secrets show oo7-keyring`；`secrets` 缺失或失败时返回空字符串。
2. **喂密码并直接 exec**：取到密码时创建匿名管道，把密码字节写入后关闭写端，将读端 `dup2` 到标准输入并直接 `execl` `oo7-daemon --replace --login`；未取到密码时直接 `execl` `oo7-daemon --replace`（锁定态启动）。`--replace` 接管可能残留的总线持有者，直接 `exec` 让 Shepherd 跟踪真实守护 PID；密码只经内存与匿名管道传递，不进命令行、不落盘。

## 排障

- `herd status oo7-daemon` 失败：查看 `~/.local/state/shepherd/oo7-daemon.log`，核对 `secrets get oo7-keyring OO7_KEYRING_PASSWORD` 与 `secrets show oo7-keyring`。
- 核对 D-Bus 持有者：`dbus-send --session --print-reply --dest=org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.GetConnectionUnixProcessID string:org.freedesktop.secrets`。
