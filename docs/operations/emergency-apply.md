<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# 没有 guix-center 时的部署与频道刷新

`./apply.scm` 是仓库根的系统与 Home 部署入口，也是没有 guix-center 或 guix-center 出故障时执行部署与刷新频道的入口。打开自己的完整配置仓库，需要 Guile、Guix 和可用的 Guix daemon。救援 ISO 不包含个人配置，先接入备份介质，或挂载已安装系统的配置目录；在 chroot 中要能访问目标系统的 store 和启动分区。

## 用法

在仓库根运行：

| 目的      | 命令                                   | 行为                                                                                                              |
| --------- | -------------------------------------- | ----------------------------------------------------------------------------------------------------------------- |
| 只列参数  | `./apply.scm --print reconfigure`      | 检查入口、频道锁与世代，打印完整 argv，不启动 Guix 或 sudo                                                        |
| 预估构建  | `./apply.scm dry-run` / `dry-run home` | Guix 解析依赖，不激活；失败最多重试 5 次，间隔 30 秒                                                              |
| 只构建    | `./apply.scm build` / `build home`     | 产物写入 store，系统和 Home 世代不变；失败最多重试 5 次，间隔 30 秒                                               |
| 应用 Home | `./apply.scm home`                     | 以当前用户从 `home.scm` 激活 Home，不提权                                                                         |
| 应用系统  | `./apply.scm reconfigure`              | 先按保留最新 20 个世代的策略删除旧系统世代，再从 `config.scm` 重配置，最后执行 `locate --update`；前两步需要 root |
| 全新安装  | `./apply.scm init /mnt`                | 只在 `/mnt` 已是挂载点时执行，不分区、不格式化；需要 root                                                         |
| 刷新频道  | `./apply.scm update [FILE]`            | 用 `FILE`（默认 `channels.scm`）刷新频道，原子写回 `channel.lock`；失败最多重试 3 次，间隔 30 秒                  |
| 检查锁    | `./apply.scm check-lock`               | 只校验 `channel.lock` 的频道固定形状，不启动 Guix；成功时静默，失败时写 stderr 并非零退出                         |

`build` 与 `dry-run` 不带目标时默认 `system`。`reconfigure` 与 `init` 执行前会逐条打印完整 argv 并要求 `y/N` 确认，回答不是 `y`/`yes` 即取消；`-y`/`--yes` 可跳过确认，`--print` 只打印不执行。选项写在命令之前，可任意排序。

所有 Guix 调用都套 `guix time-machine -C channel.lock --`。系统配置内嵌了 Home，系统应用成功后不必再以 root 调用 Home；独立操作 Home 须退出 root shell。缺锁时优先从对应的 Git 提交恢复，不要为绕过报错改用当前频道。构建成功不等于能在目标机启动；运行失败时保留日志与旧世代。不能启动时先从引导菜单选择已知可用的一代；源码恢复与切换系统世代是两件事。

`reconfigure` 之后的 `locate --update` 若失败，先看系统已经指向哪一代，不要把索引更新失败当成系统没有激活。

## 没有 Guile 的 live 环境

救援 ISO 的默认环境可能没有 `guile`。用 Guix 提供解释器即可，外层不必再锁频道，`apply.scm` 自己的 Guix 调用一律使用 `channel.lock`：

```bash
guix shell guile -- ./apply.scm reconfigure
guix shell guile -- ./apply.scm --print home
```

磁盘解锁及挂载顺序见 [救援 chroot](rescue-chroot.md)。
