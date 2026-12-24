# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
#
# SPDX-License-Identifier: MIT

# denv — 旧环境管理命令到 mise + direnv 的薄转发层（项目配置用 mise.toml / .envrc）

function denv -d "将旧 denv 子命令转发给 mise（工具/环境）与 direnv（目录环境）"
    set -l cmd $argv[1]
    set -l rest $argv[2..]
    test -z "$cmd"; and set cmd help

    if not contains -- $cmd help -h --help
        if not type -q mise
            echo "denv: 找不到 mise（需在 Guix home 启用 mise 包）" >&2
            return 127
        end
    end

    switch $cmd
        case help -h --help
            echo "denv 已迁移到 mise + direnv，常用命令转发："
            echo "  denv init [tool...]    → mise use（无参时创建 mise.toml）"
            echo "  denv shell <tool@ver>  → mise shell"
            echo "  denv list              → mise ls"
            echo "  denv status            → mise ls --current + direnv status"
            echo "  denv load|reload|allow → direnv allow"
            echo "  denv remove <tool...>  → mise use --remove"
            echo "  denv doctor            → mise doctor + direnv status"
            echo "  其他子命令              → mise <cmd> ..."
        case init
            if test (count $rest) -gt 0
                command mise use $rest
            else if not test -e mise.toml -o -e .mise.toml
                printf '[tools]\n' > mise.toml
                echo "已创建 mise.toml；用 denv init <tool>@<version> 声明工具"
            else
                command mise ls --current
            end
            test -e .envrc; and command direnv allow
        case shell
            command mise shell $rest
        case list ls
            command mise ls $rest
        case status
            command mise ls --current $rest 2>/dev/null
            command direnv status
        case load reload allow
            command direnv allow $rest
        case remove uninstall rm
            if test (count $rest) -gt 0
                command mise use --remove $rest
            else
                command direnv deny
            end
        case doctor
            command mise doctor $rest
            command direnv status
        case '*'
            command mise $cmd $rest
    end
end
