# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
#
# SPDX-License-Identifier: MIT

# denv 是 mise + direnv 的薄转发层，补全只需列出转发子命令与常见工具名。

function __fish_denv_tools
    echo python node rust go java dotnet bun deno ruby php
end

complete -c denv -f -n "__fish_use_subcommand" -a init -d "mise use（无参创建 mise.toml）"
complete -c denv -f -n "__fish_use_subcommand" -a shell -d "mise shell 临时设置工具版本"
complete -c denv -f -n "__fish_use_subcommand" -a list -d "mise ls 列出工具"
complete -c denv -f -n "__fish_use_subcommand" -a ls -d "mise ls 别名"
complete -c denv -f -n "__fish_use_subcommand" -a status -d "mise 当前工具 + direnv 状态"
complete -c denv -f -n "__fish_use_subcommand" -a load -d "direnv allow"
complete -c denv -f -n "__fish_use_subcommand" -a reload -d "direnv allow"
complete -c denv -f -n "__fish_use_subcommand" -a allow -d "direnv allow"
complete -c denv -f -n "__fish_use_subcommand" -a remove -d "mise use --remove 移除工具"
complete -c denv -f -n "__fish_use_subcommand" -a uninstall -d "remove 别名"
complete -c denv -f -n "__fish_use_subcommand" -a rm -d "remove 别名"
complete -c denv -f -n "__fish_use_subcommand" -a doctor -d "mise doctor + direnv status"
complete -c denv -f -n "__fish_use_subcommand" -a help -d "显示转发映射"
complete -c denv -f -n "__fish_seen_subcommand_from init shell remove" -a "(__fish_denv_tools)"
complete -c denv -n "__fish_seen_subcommand_from help" -l help -s h -d "显示转发映射"
