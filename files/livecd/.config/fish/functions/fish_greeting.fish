# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
#
# SPDX-License-Identifier: MIT

# livecd fish_greeting — Live ISO 欢迎信息；见 docs/scripts/desktop/misc-scripts.md §livecd fish 函数

function fish_greeting
    set_color brcyan
    echo "Guix Rescue/Install Live — live/root 密码锁定 · SSH 默认关闭"
    set_color normal
    echo "network : nmtui          rescue : tty3-6 root → rescue-chroot.sh status|mount|chroot|umount"
    echo "install : 使用安装器，或从自己的配置仓库运行 ./apply.scm init /mnt"
    echo "manual  : info guix      README : ~/Desktop/README.txt"
end
