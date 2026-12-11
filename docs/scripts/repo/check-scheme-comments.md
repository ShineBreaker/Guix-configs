<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# check-scheme-comments.py — Scheme 注释格式检查

`tools/check-scheme-comments.py` · 不部署（手动执行）· 调用方：改完 `.scm` 后的收尾检查

规则权威清单是根 `AGENTS.md` 的「Scheme 注释规范」，本脚本是其实现。

## 用法

```bash
python3 tools/check-scheme-comments.py            # 检查全部受管 .scm
python3 tools/check-scheme-comments.py FILE...    # 只检查指定文件
```

输出 `路径:行号: 错误|警告: 说明`；有错误退出 1，警告（标题超 10 字、正文超 90 字）不影响退出码。

## 实现与约束

- 逐字符扫描，跳过字符串、`#\;` 字符字面量与 `#| |#`、文件首 `#! !#` 块；深度 0 的独占行注释按连续行分块，其余按括号深度归入 define 内部。
- 受管文件取 `git ls-files -co` 的 `.scm`，排除 `tmp/`、`.automation-state/`、`dotfiles/mutable/agents/skills/`；子模块内容不在 git 清单里，天然不检查。
- 「声明类文件必须有头部」的路径清单写在脚本顶部的 `STRICT_PREFIX` / `STRICT_FILES`，与 `AGENTS.md` 规则 2 保持一致。
