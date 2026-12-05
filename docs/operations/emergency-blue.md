<!-- SPDX-License-Identifier: MIT -->

# 没有图形界面或 blue 时部署

打开自己的完整配置仓库，需要 Guile、Guix 和可用的 Guix daemon。救援 ISO 不包含个人配置，先接入备份介质，或挂载已安装系统的配置目录。在 chroot 中要能访问目标系统的 store 和启动分区。

| 目的 | 在仓库根运行 | 结果 |
| --- | --- | --- |
| 看即将执行的命令 | `./apply.scm --print reconfigure` | 只检查入口、频道锁与世代并打印参数，不启动 Guix 或 sudo |
| 预估系统 / Home | `./apply.scm dry-run` / `./apply.scm dry-run home` | Guix 解析依赖，可能查询替代服务器；不激活 |
| 只构建 | `./apply.scm build` / `./apply.scm build home` | 产物在 store，系统和 Home 世代不变 |
| 应用 Home | `./apply.scm home` | 从 `home.scm` 激活当前用户环境，请以该用户执行 |
| 应用系统 | `./apply.scm reconfigure` | 由操作者确认并运行；按本机策略修剪后从 `config.scm` 重配置，覆盖内嵌 Home |
| 全新安装 | `./apply.scm init /mnt` | 仅在自行核对设备、分区、挂载及启动方式后执行，不会替你分区；/mnt 不是挂载点时拒绝 |

所有 Guix 调用使用 `guix time-machine -C source/channel.lock --`。缺锁应从可信本地备份或对应提交恢复；不应为绕过报错而改用当前频道。构建成功不等于能在目标机启动，运行失败时保留日志和旧世代。不能启动时先从引导菜单选择已知可用的一代；源码恢复与切换系统世代是两件事。

系统配置内嵌了 Home，系统应用成功后不必再以 root 调用 Home。独立操作 Home 须退出 root shell。系统重配置之后的 locate 更新若失败，先看系统已经指向哪一代，不要把索引更新失败当成系统没有激活。

## 命令兼容

在仓库根运行 `tools/emergency-blue.sh home|rebuild` 或 `tools/emergency-blue.sh init /mnt` 也会进入同一个脚本。该兼容入口的 `--dry-run` 会跑 Guix 构建预估；blue 的 `--dry-run` 只打印参数。单独检查历史 Org 存档与部署无关。

需要 blue 的其他维护命令时，可在仓库中运行 `./tools/bootstrap.sh` 进入临时环境。磁盘解锁及挂载顺序见 [救援 chroot](rescue-chroot.md)。
