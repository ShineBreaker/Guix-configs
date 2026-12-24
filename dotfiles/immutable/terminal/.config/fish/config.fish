# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
#
# SPDX-License-Identifier: MIT

# 关掉 fish 原生问候语：欢迎输出由 conf.d/20-greeting.fish 的 fastfetch 承担。
set -g fish_greeting ''

if status is-interactive
    # 交互会话专属设置：mise 目录环境钩子（工具版本与 env）；direnv hook 已由 Guix Home 的 10-source.fish 注入。
    if type -q mise
        mise activate fish | source
    end
end
