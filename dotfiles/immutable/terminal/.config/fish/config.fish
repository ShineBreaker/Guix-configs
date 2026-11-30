# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
#
# SPDX-License-Identifier: MIT

# 关掉 fish 原生问候语：欢迎输出由 conf.d/20-greeting.fish 的 fastfetch 承担。
set -g fish_greeting ''

if status is-interactive
    # 交互会话专属设置
end

# MiniMax Code CLI（用 $HOME 而非绝对路径，换用户名不必改）
fish_add_path -g "$HOME/.minimax-code/bin"
