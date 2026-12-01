<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# git 全局钩子 — 会话感知的 commit 规范校验与仓库 hook 转发

`dotfiles/immutable/utilities/.config/git/hooks/` · 部署到 `~/.config/git/hooks/`（`core.hooksPath` 指名，须 `blue home`）· 调用方：本机所有 git 命令

## 用法

人工提交与 agent 提交共用同一份 hook，区别只在判定结果：

| 会话  | header 骨架 / 结尾句号 / 100 字符 | 身份与远端平台一致性   | 仓库自身 hook |
| ----- | --------------------------------- | ---------------------- | ------------- |
| agent | 阻断                              | 阻断                   | 照常转发      |
| 人工  | 放行                              | 仅 stderr 提示，不阻断 | 照常转发      |

`--no-verify` 对两种会话同样有效。在 agent 会话里想按人工方式提交，用 `GIT_HOOK_AGENT=0 git commit ...`。

## 会话判定

命中即止，顺序如下：

1. `GIT_HOOK_AGENT` 显式指定：`1/true/yes/on` 视为 agent，`0/false/no/off` 视为人工。
2. 环境标记：`AI_AGENT`、`PI_CODING_AGENT=true`、`CLAUDECODE`、`CLAUDE_CODE_ENTRYPOINT`、`GEMINI_CLI`、`OPENCODE`、`CURSOR_AGENT`。这些只由 harness 注入给子进程，`source/config.org` 的会话环境变量表里没有它们，人工 shell 不会带。
3. 进程祖先：从 hook 的祖父进程向上最多 32 层，匹配已知 agent 可执行名（`pi`、`claude`、`codex`、`gemini`、`opencode`、`aider` 等）。第一层（git 自身）跳过，因为 git 的命令行里可能带着提交信息原文；node / bun 类 harness 的可执行文件是解释器，另看脚本路径的父目录。

`/proc` 不可读时按人工处理（放行）：这条规则约束的是 agent 的提交习惯，判不出来时宁可放过。

## 校验项

- Header 骨架 `<type>(<scope>)?!?: <subject>`，type 取自 `~/.config/git/gitmessage` 的类型表。
- subject 末字符不是句号（`.` 或 `。`）。
- 整条消息不超过 100 字符：注释行与行尾空白不计，空行计 1 字符。
- `Merge` / `Revert` / `fixup!` / `squash!` 开头的 git 自身生成消息直接放行。
- 身份与远端一致（agenote F058）：GitHub 远端配 `ShineBreaker <102544159+ShineBreaker@users.noreply.github.com>`，Codeberg 远端配 `BrokenShine <brokenshine@noreply.codeberg.org>`。一个仓库同时挂两个平台的远端时两边都会校验。

## 实现与约束

- 判定与校验都在 `commit-msg` 一个文件里，没有跨文件依赖。
- `forward-to-repo-hook` 与同名的四个 stub（`post-checkout`、`post-commit`、`post-merge`、`pre-push`）把 `core.hooksPath` 挤掉的仓库自身 hook 接回来：stub 以文件名当 hook 名调转发器，转发器执行 `<git-dir>/hooks/<hook>`，参数与 stdin 透传。仓库 hook 失败不阻断 git 操作（与 hook 不存在同义）。
- `commit-msg` 通过后自行转发一次仓库 hook；转发对人工与 agent 都执行，只有 agent 的校验失败会提前退出。

## 排障

- 人工提交被拦：看报错是不是「身份与远端平台不一致」——那是 local config 与远端平台串台，用 `git config user.name/user.email` 修正。
- agent 提交没被校验：`GIT_HOOK_AGENT=1 git commit ...` 强制校验，用来确认 hook 本身是否生效；仍然放行说明 `core.hooksPath` 没指向 `~/.config/git/hooks`。
- 部署位与源不一致：`md5sum ~/.config/git/hooks/commit-msg` 与仓库源比对，不一致就 `blue home`。
