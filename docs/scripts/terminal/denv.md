<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# denv — mise + direnv 的薄转发函数

`dotfiles/immutable/terminal/.config/fish/functions/denv.fish` · immutable → `~/.config/fish/functions/denv.fish`（改后须 `guix-center home`）· 交互 shell 手动调用，补全在 `completions/denv.fish`

项目运行时版本管理由上游 `mise`（`mise.toml`，`config.fish` 中 `mise activate fish | source` 自动激活）与 `direnv`（`.envrc`）承担；`denv` 是 61 行的 fish 薄转发函数。

## 用法

```text
denv init [tool...]    → mise use（无参时创建 mise.toml，存在 .envrc 时 direnv allow）
denv shell <tool@ver>  → mise shell
denv list | ls         → mise ls
denv status            → mise ls --current + direnv status
denv load|reload|allow → direnv allow
denv remove|rm [tool]  → mise use --remove（无参时 direnv deny）
denv doctor            → mise doctor + direnv status
denv <其他子命令>       → 透传给 mise
```

## 依赖

- `mise` 与 `direnv` 由 `packages/home-devtools.scm` 安装；`direnv` 钩子由 Guix Home 的 `10-source.fish` 注入，`mise` 钩子由 `config.fish` 注入。
