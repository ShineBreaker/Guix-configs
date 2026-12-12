<!-- SPDX-License-Identifier: MIT -->

# 构建 Live 救援镜像

两个变体是独立的 Guix System 声明：[桌面](../../iso/live-iso-desktop.scm)、[最小系统](../../iso/live-iso-minimal.scm)。它们以 `make-installation-os` 为基底，共用 `channel.lock`，不参与主机 System 或 Home 的装配。修改这里的文件即可，不需要 Org 或 tangle。

| 变体 | 启动后 |
| --- | --- |
| desktop | XFCE、labwc、greetd 的 live 会话，NetworkManager 提供联网；救援操作切到 root TTY |
| minimal | tty1 保留文本安装器与 connman，tty3–6 是救援 shell |

在仓库根运行：

```sh
guix-center repo-tools build-iso                    # 不传变体时依次构建 desktop 与 minimal
guix-center repo-tools build-iso variants=minimal   # 也可只指定 desktop 或 minimal
guix-center repo-tools build-iso dry=1              # 只打印将执行的命令
# 没有 guix-center 时直接跑插件动作脚本，同一份锁、无需 root：
guix-center/plugins/repo-tools/build-iso --direct minimal
```

插件按 desktop、minimal 顺序去重，未知变体报错。产物为 `dist/jeans-<variant>-<YYYYMMDD>.<system>.iso`，如 `jeans-minimal-20261206.x86_64-linux.iso`。助手只在成功获得镜像文件后创建目的目录、拷贝产物。用虚拟机分别从镜像启动，检查桌面或安装器、网络与救援 TTY；只看到文件或成功求值并不能证明能启动。

## 带什么，不带什么

镜像带 Live 专用骨架（`files/livecd/`）；救援工具与手册不进镜像，操作者克隆或接入配置仓库后从仓库运行（`tools/rescue-chroot.sh`、`./apply.scm`、docs/operations/ 手册）。**不要把仓库根递归作为 local-file**：Git 忽略规则不会阻止私钥、未提交配置或本地笔记进入共享 store 和 ISO。个人配置由操作者从单独介质或已挂载系统提供；机器拓扑通过 `INFO_SCM` 指向那份仓库的 `information.scm`。不要对该目录做未审阅的镜像分发。

## 易错点

- 安装器在 `(gnu system install)`。desktop 删除 tty1 的 kmscon 时同时处理 console-font 依赖；替换 connman 时需要显式提供 networking。
- 服务列表用 `append` 合并，避免将整个列表当作单个服务。真实构建或启动才能验证服务依赖和引导。
- 配置中列出的相对路径相对于 `iso/`；`tools/build-image.scm` 要在 Guix 的 `repl --` 中运行，不用裸 Guile。

相关：[镜像落地助手](../scripts/repo/build-image.md)、[救援与挂载](rescue-chroot.md)、[无图形部署](emergency-apply.md)。
