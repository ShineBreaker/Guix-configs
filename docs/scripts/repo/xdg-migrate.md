<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# xdg-migrate — 把遗留在 `$HOME` 顶层的应用目录并入 XDG 路径

`tools/xdg-migrate.sh` · 不部署（手动执行） · 人工在 Home 配置生效后运行

## 用法

```bash
./tools/xdg-migrate.sh            # 试运行，只打印计划
./tools/xdg-migrate.sh --apply    # 执行迁移与清理
```

执行顺序固定：先 `guix-center home` 让 `xdg-basedir-env-vars` 生效，再重新登录让新环境变量进入会话，然后试运行核对清单，最后 `--apply`。顺序颠倒时应用仍在写 `$HOME`，迁移后的目录会被重新创建。

脚本只有 `--apply` 一个开关，默认动作是纯打印。执行完的备份在 `$XDG_STATE_HOME/xdg-migrate/backup-<时间戳>`，确认无误后自行删除。

## 实现与约束

- **目标表是配置的镜像**：去向写死在脚本里的 `plan_moves` 中，与 home 环境变量集合的 `xdg-basedir-env-vars` 一一对应。脚本不读环境变量决定去向；`check_var` 只比对并报警，避免在 `PI_CODING_AGENT_DIR` 这类被上层会话改写的变量上走错位置。
- **合并语义**：目标不存在时整体 `mv`；目标已存在时 `cp -a -u` 按文件名合并，同名文件以修改时间较新的为准，然后把源整份移入备份。绝不删除，备份与源同分区，`mv` 不产生额外占用。
- **`.cargo` 只并 `registry`**：`~/.cargo/bin` 是 rustup 代理软链，直接并入会顶掉 `$CARGO_HOME/bin` 里的真实 `cargo`；`env`、`env.fish` 指向旧路径，锁文件在目标目录已有。这些一起进备份，只把 `rustup` 可执行文件单独放到 `$CARGO_HOME/bin`。
- **`.pi` 特例**：旧布局把配置根嵌在 `~/.pi/agent/` 下，直接并入会得到 `~/.config/pi/agent/`，因此先把 `agent/` 的内容并进 `~/.config/pi/`，再把 `~/.pi` 整份移入备份。
- **rustup 软链**：`~/.rustup` 挪到 `$RUSTUP_HOME` 后，`~/.local/bin` 里指向旧工具链的软链会悬空，`repoint_rustup_links` 按旧前缀重指。
- **只清理有接管者的文件**：`~/.gitconfig`、`~/.gitignore`、`~/.claude.json` 只有在 XDG 侧对应文件存在时才移走，否则打印跳过，避免在没有替代品时把配置弄丢。
- **不动的条目**：`.var`（Flatpak）、`.pki`（NSS）、`.java`、`.dartServer`、`.dart-tool`、`.android`、`.mylogin.cnf`、`.mozilla`、`.minecraft`、`.i18nupdatemod` 与一批 Electron 应用自建的 `~/.<name>` 都没有上游开关；`.ssh`、`.face`、`.profile`、`.bashrc`、`.guile`、`.Xdefaults` 由系统或 Guix 部署位决定。脚本在末尾原样列出。
- **幂等**：条目没了就跳过，重复执行只打印剩余项。

## 排障

`--apply` 之后同名目录又被创建，说明对应的环境变量没进当前会话。用 `printenv <变量>` 核对，缺了先重新登录；`PI_CODING_AGENT_DIR` 由 Cindy 会话临时改写，不影响 `~/.config/pi` 的迁移结果。

`wget` 报 `WGETRC points to ... which couldn't be accessed` 时，`~/.config/wget/wgetrc` 还没部署，先 `guix-center home`。
