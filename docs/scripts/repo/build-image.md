<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# build-image.scm — ISO 产物落地助手

`tools/build-image.scm` · 不部署（以仓库内路径调用） · `guix-center/plugins/repo-tools/build-iso`，即 `guix-center repo-tools build-iso`

## 用法

```bash
guix repl -- tools/build-image.scm DST OS-FILE --image-type=iso9660
# 实际执行的形状（time-machine 前缀由插件的 %guix 补上）：
guix time-machine --channels=channel.lock -- repl -- \
  tools/build-image.scm dist/jeans-desktop-YYYYMMDD.x86_64-linux.iso \
  iso/live-iso-desktop.scm --image-type=iso9660
```

`DST` 是产物落点，`OS-FILE` 与其余参数原样 `apply` 给 `guix system image`。参数个数不符就打 usage 到 stderr、退出 1。

## 实现与约束

- 必须经 `guix repl` 子进程运行：脚本依赖 `(guix build utils)`、`(guix scripts system)` 等 Guix 模块。
- `guix repl` 后的参数要带 `--`，否则 `--image-type=iso9660` 会被 guix 自身当成选项解析并退出 1。
- 频道锁定由调用方负责，脚本自身不锁频道、不需要 sudo；插件的 `%guix` 统一套 `guix time-machine --channels=channel.lock --`。
- 脚本从 `guix system image` 的 stdout 取单个存在的镜像文件路径；取不到就非零退出，不把旧产物误报为新构建。
- 拷贝前 `mkdir-p` 父目录，拷完 `make-file-writable`：store 副本只读，改为可写供后续签名或读取。
- ISO 变体选择与文件名拼装在插件里；脚本只负责构建和拷贝。
