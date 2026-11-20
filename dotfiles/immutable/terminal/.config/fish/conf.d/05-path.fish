# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
#
# SPDX-License-Identifier: MIT

## PNPM：不设 PNPM_HOME，global 安装已废弃（anchors 冻结 pnpm/npm global）；
## store 位置由 XDG_DATA_HOME 推导，仍是 ~/.local/share/pnpm/store，不受影响

## User
fish_add_path -g -a $HOME/.local/bin
