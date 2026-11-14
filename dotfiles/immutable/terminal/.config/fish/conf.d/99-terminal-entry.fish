# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
#
# SPDX-License-Identifier: MIT

# 99-terminal-entry.fish — 交互终端自动接入 tmux
#
# 目的：任何宿主（kitty / ghostty / wu / Qoder / VSCodium / zcode / Emacs
# ghostel …）里起的交互 fish 都接到同一个 tmux server——关掉宿主窗口进程不死，
# 环境由 server 统一，不再随宿主继承。
#
# 为什么挂在 fish_prompt 事件上而不在 conf.d 顶层直接执行：
# 实测 fish 4.7.1 的加载顺序是 conf.d → config.fish（vendor share/config.fish
# 在末尾 source conf.d，用户 config.fish 更晚）。顶层 exec 会把 config.fish 的
# fish_add_path 等初始化一起吞掉。fish_prompt 是配置全部就绪后、首个提示符
# 渲染前触发的第一个事件，既保证顺序又只在交互会话发生。

function __terminal_entry_on_prompt --on-event fish_prompt --description '首次提示符前把终端接入 tmux 会话'
    functions -e __terminal_entry_on_prompt

    set -q TMUX; and return                   # 已在 tmux 内，防嵌套
    set -q TERMINAL_ENTRY_DISABLE; and return # 逃生门：单次终端不接入
    set -q HERDR_ENV; and return              # herdr 自带 workspace/pane 会话，不再套 tmux
    if not set -q TERMINAL_ENTRY_FORCE
        set -q SSH_CONNECTION; and return     # 远程会话默认不接管
        set -q SSH_TTY; and return
        set -q CONTAINER_ID; and return       # distrobox / toolbox 容器内
    end
    command -q tmux; or return

    # 脚本失败时输出为空，按「不接入」处理（宁可留普通 shell 也不吞掉终端）。
    set -l target (~/.config/tmux/scripts/terminal-entry 2>/dev/null)
    test -n "$target"; or return

    # 不复用 exec：attach 正常 detach 后回到本 shell，而不是掉回桌面。
    ~/.config/tmux/scripts/attach-entry $target --create -c $PWD
end
