<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# guix-center-plugins — 仓库插件与共享运行时

`guix-center/plugins/{_lib,submodules,repo-tools}/` · 仓库插件，不部署 · guix-center 1.1.0 及以上的命令行 `guix-center <插件> <动作> [key=value…]`，或直接运行入口脚本

两个 Guile 插件共用一份运行时，每个动作一个入口脚本。`mutable-stow` 是 Python 实现的同类插件，见 [stow.md](stow.md)。插件协议（声明文件、scan 报告、动作请求）以 guix-center 仓库的 `docs/PLUGINS.md` 为准。

## 用法

两种调用形态跑的是同一份实现，差别只在参数怎么传：

```bash
# 插件模式：由 guix-center 打开仓库后调用，参数写成 key=value
guix-center submodules update dry=1
guix-center repo-tools structor targets=dotfiles/AGENTS.md depth=2 dry=1

# 直接模式：入口脚本加 --direct，参数用位置形式，不依赖 guix-center
guix-center/plugins/submodules/update --direct --dry-run
guix-center/plugins/repo-tools/structor --direct --dry-run dotfiles/AGENTS.md
```

| 插件       | 动作              | 作用                                                        | 参数                                |
| ---------- | ----------------- | ----------------------------------------------------------- | ----------------------------------- |
| submodules | `update`          | 各子模块 fetch 并快进到 `origin/main`，有变化则提交 gitlink | `dry=1`                             |
| submodules | `push-submodules` | 推送自有的子模块                                            | 无                                  |
| submodules | `push`            | 推送子模块，提交变化的 gitlink，再推送主仓库                | 无                                  |
| repo-tools | `build-iso`       | 构建 Live ISO                                               | `variants=desktop,minimal`、`dry=1` |
| repo-tools | `format`          | 运行 `tools/doc-format.sh`                                  | `files=a,b`、`check=1`、`dry=1`     |
| repo-tools | `structor`        | 重写文档里的 structor 目录树块                              | `targets=a,b`、`depth=N`、`dry=1`   |
| repo-tools | `resign`          | 给未推送区间里本人未签名的提交补签                          | `base=REV`、`dry=1`                 |
| repo-tools | `secret-scan`     | 按 `%secret-patterns` 扫描疑似密钥                          | `dir=DIR`、`patterns="正则 正则"`   |
| repo-tools | `reuse`           | 运行 `reuse annotate` 补 SPDX 头                            | 无                                  |
| repo-tools | `clean-artifacts` | 删除编译产物与缓存                                          | `dry=1`                             |

`dry=1`（直接模式 `--dry-run`）下，经 `%run` 与 `%run/soft` 的命令只打印一行 `[预演]` 命令，不执行；读取类命令照常真跑。

直接模式里 `build-iso` 的变体、`format` 的文件、`structor` 的目标、`resign` 的基线、`secret-scan` 的目录与正则都用位置参数，顺序同上表；`--repo=<仓库根>` 或 `--repo <仓库根>` 指定仓库根。

## _lib/plugin-runtime

入口脚本先 `load` 本文件，再调 `runtime-init`（动作）或 `runtime-scan-init`（scan）。

- 只依赖 Guile 自带的 `(ice-9 …)` 与 `(srfi …)`。JSON 的解析与输出是自带的，因为本机的 Guile 3.0.9 没有内置 JSON 模块。
- 文件名不带 `.scm` 后缀：`tools/check-scheme-comments.py` 把 `guix-center/` 列为声明类目录，带后缀就会按声明类的头部规范检查。
- 运行模式由命令行是否含 `--direct` 显式决定。插件模式从 stdin 读 guix-center 传入的 JSON 请求（`args` 与 `repo`）；仓库根依次取环境变量 `GUI_CENTER_REPO`、请求里的 `repo`、从脚本位置向上三级推导出的 `<仓库根>/guix-center/plugins/<id>`。
- 两种模式都会 `chdir` 到仓库根，动作代码里 `(getcwd)` 即仓库根。
- 失败只有两种出口：`plugin-fail` 打一行到 stderr 并以 1 退出；`%run` 在子进程非零退出时带着 argv 以同一退出码退出。`%run/soft` 只返回退出码，由调用方决定告警还是继续。
- scan 是插件协议的必填项。两个插件都不声明 `page`，界面不显示它们的 scan，所以 `scan` 只输出空的 `sections` 与 `notices`。

## submodules

子模块清单取自 `.gitmodules` 的 `path` 与 `url`，按路径排序。

- `update` 逐个处理：未 init、有未提交改动、fetch 失败、非快进的子模块一律跳过并在 stderr 告警，保留现场。detached HEAD 时 `checkout origin/main`，在分支上时 `merge --ff-only origin/main`。有变化的子模块以 `chore(submodules): bump 子模块` 提交，先试签名提交，签名失败则降级为无签名提交并告警。
- 两个推送动作共用一个循环：只推 URL 含 `/ShineBreaker/` 的子模块，推 `HEAD:main`。`push` 另外提交变化的 gitlink 并推主仓库的 `HEAD:main`，任一失败以退出码 1 汇总。
- 远端分支写死 `origin/main`。

## repo-tools

- `build-iso` 先以只读形态跑 `apply.scm check-lock`（预演下也真跑），再对每个变体执行 `guix time-machine --channels=channel.lock -- repl -- tools/build-image.scm …`，产物写到 `<仓库根>/dist/`。构建细节见 [build-image.md](build-image.md)。
- `structor` 只重写含 `<!-- structor:begin … -->` 标记的文件，标记行可带 `depth=N` 覆盖默认深度 4（环境变量 `ORG_STRUCTOR_DEPTH` 同效）；不传 `targets` 时扫描全仓库里带标记的 `AGENTS.md` 与 `README.md`。目录树的可见性由 `git ls-files --cached --others --exclude-standard` 决定。写回经临时文件加 rename，是原子的；环境变量 `ORG_STRUCTOR_DRY` 非空等同预演。
- `resign` 的区间默认 `origin/main..HEAD`。它列出 `%signature-email` 名下未签名的提交，再执行 `git rebase --exec "git commit --amend --no-edit -S"`；签名状态为 E 或 B 的提交只报告，不重签。
- `secret-scan` 默认扫 `dotfiles/immutable`，只看 `%secret-exts` 列出的扩展名，逐条正则跑 `grep -HrnIE`。命中时以退出码 1 结束；环境变量 `GUIX_SECRET_SCAN_FAIL_ON_FIND=0` 时只告警。
- `clean-artifacts` 递归删除 `.git` 之外所有名为 `__pycache__` 的目录，其余目标用 `find -delete`。两者都会进入子模块目录。

## 排障

| 现象                               | 原因与处理                                                                                           |
| ---------------------------------- | ---------------------------------------------------------------------------------------------------- |
| `无法推导配置仓库根`               | 入口脚本不在 `<仓库根>/guix-center/plugins/<id>/` 下，直接模式推导不出仓库根；加 `--repo=<仓库根>`。 |
| 插件模式报 JSON 非法               | stdin 不是 guix-center 传入的请求。手工运行入口脚本要加 `--direct`。                                 |
| `guix-center <插件> scan` 报未找到 | `scan` 不是动作，协议只调用 `plugin.scm` 里声明的动作。                                              |
