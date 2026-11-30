# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
#
# SPDX-License-Identifier: MIT

# 99-terminal-entry.fish — 交互终端自动接入 zellij
#
# 目的：任何宿主（kitty / ghostty / wu / Qoder / VSCodium / zcode / Emacs
# ghostel …）里起的交互 fish 都接入自己的 zellij session——关掉宿主窗口
# 进程不死，重开终端在同目录自动恢复现场。
#
# 与旧 tmux 链路的设计差异：
#   - 一个 shell 一个 session，永不共享；第二个同目录终端自动落到
#     <slug>-2，不镜像、不抢视图。
#   - 不探测宿主类型：session 身份纯粹是「目录」，kind@ 前缀体系废除。
#   - 环境走 POSIX 原生继承：zellij 每 session 一个 server 进程，
#     不存在 tmux 的 server 全局环境冻结问题。
#
# 为什么挂在 fish_prompt 事件上而不在 conf.d 顶层直接执行：
# 实测 fish 4.7.1 的加载顺序是 conf.d → config.fish（vendor share/config.fish
# 在末尾 source conf.d，用户 config.fish 更晚）。顶层 exec 会把 config.fish 的
# fish_add_path 等初始化一起吞掉。fish_prompt 是配置全部就绪后、首个提示符
# 渲染前触发的第一个事件，既保证顺序又只在交互会话发生。

function __terminal_entry_on_prompt --on-event fish_prompt --description '首次提示符前把终端接入 zellij 会话'
    functions -e __terminal_entry_on_prompt

    set -q ZELLIJ; and return                   # 已在 zellij 内，防嵌套
    set -q TMUX; and return                     # tmux 兼容期守卫：tmux 里的 shell 不再套 zellij
    set -q TERMINAL_ENTRY_DISABLE; and return   # 逃生门：单次终端不接入
    set -q HERDR_ENV; and return                # herdr 自带 workspace/pane 会话，不再套复用器
    if not set -q TERMINAL_ENTRY_FORCE
        set -q SSH_CONNECTION; and return       # 远程会话默认不接管
        set -q SSH_TTY; and return
        set -q CONTAINER_ID; and return         # distrobox / toolbox 容器内
    end
    command -q zellij; or return

    # 脚本失败时退出码非零，按「不接入」处理（宁可留普通 shell 也不吞掉终端）。
    # 不 exec：detach 后回到本 shell，而不是掉回桌面。
    ~/.config/zellij/scripts/zellij-entry $PWD
end
