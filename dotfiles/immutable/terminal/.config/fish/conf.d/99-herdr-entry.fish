# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
#
# SPDX-License-Identifier: MIT

# 99-herdr-entry.fish — quick-access 下拉面板自动进入 Herdr
#
# 判定依据是面板自己的控制 socket：quick-access-terminal.conf 给面板设了
# listen_on=unix:@kitty-quick-access，kitty 运行时在名字后追加 -<pid>，面板里的
# 子进程继承同名 KITTY_LISTEN_ON（如 unix:@kitty-quick-access-13294）；普通
# kitty 窗口没有这个值，不会被接管。
#
# 挂在 fish_prompt 事件上而不在 conf.d 顶层执行：fish 4.7 的加载顺序是
# conf.d → config.fish，顶层 exec 会把 config.fish 的初始化一起吞掉。
# fish_prompt 是配置全部就绪后、首个提示符渲染前触发的第一个事件。
#
# exec：herdr 顶替 fish，面板里退出或分离 herdr 即关闭面板；再按 Mod+A
# 会重建面板并重新 attach。会话本体由 herdr 的常驻 server 持有，不在面板里。

function __herdr_entry_on_prompt --on-event fish_prompt --description '在 quick-access 面板首个提示符前进入 Herdr'
    functions -e __herdr_entry_on_prompt

    set -q HERDR_ENV; and return                    # 已在 herdr 内，防嵌套
    set -q HERDR_ENTRY_DISABLE; and return          # 逃生门：本次面板留普通 shell
    string match -q 'unix:@kitty-quick-access*' -- "$KITTY_LISTEN_ON"; or return
    command -q herdr; or return                     # herdr 缺失时保留 shell

    exec herdr
end
