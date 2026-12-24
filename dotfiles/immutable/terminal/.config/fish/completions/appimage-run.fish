# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
#
# SPDX-License-Identifier: MIT

# appimage-run 极简 CLI 补全（install/run/try/uninstall/list）。

function __fish_appimage_run_apps
    set -l root $HOME/.local/share/appimages
    if set -q XDG_DATA_HOME; and test -n "$XDG_DATA_HOME"
        set root $XDG_DATA_HOME/appimages
    end
    if test -d "$root"
        for d in $root/*/
            path basename $d
        end
    end
end

complete -c appimage-run -f
complete -c appimage-run -n "__fish_use_subcommand" -a install -d "安装 AppImage 并写桌面快捷方式"
complete -c appimage-run -n "__fish_use_subcommand" -a run -d "运行已安装应用"
complete -c appimage-run -n "__fish_use_subcommand" -a try -d "临时运行 AppImage（不安装）"
complete -c appimage-run -n "__fish_use_subcommand" -a uninstall -d "卸载应用与快捷方式"
complete -c appimage-run -n "__fish_use_subcommand" -a list -d "列出已安装应用"
complete -c appimage-run -n "__fish_seen_subcommand_from install try" -F
complete -c appimage-run -n "__fish_seen_subcommand_from run uninstall" -a "(__fish_appimage_run_apps)"
complete -c appimage-run -n "__fish_seen_subcommand_from install uninstall" -l yes -d "覆盖/直接卸载"
complete -c appimage-run -s h -l help -d "显示帮助"
