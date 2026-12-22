#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
#
# SPDX-License-Identifier: MIT

# xdg-migrate — 把遗留在 $HOME 顶层的应用目录并入 XDG 路径
# 文档：docs/scripts/repo/xdg-migrate.md

set -euo pipefail

PROG=${0##*/}
MODE=dry
COUNT=0
STAMP=$(date +%Y%m%d-%H%M%S)

xdg_config=${XDG_CONFIG_HOME:-$HOME/.config}
xdg_data=${XDG_DATA_HOME:-$HOME/.local/share}
xdg_cache=${XDG_CACHE_HOME:-$HOME/.cache}
xdg_state=${XDG_STATE_HOME:-$HOME/.local/state}
BACKUP_ROOT=$xdg_state/xdg-migrate/backup-$STAMP

warn() { printf '%s: %s\n' "$PROG" "$*" >&2; }
die() {
  warn "$*"
  exit 1
}

usage() {
  cat <<'EOF'
用法: xdg-migrate [--apply]

默认只打印计划动作，不改动任何文件。

  -a, --apply   执行迁移：旧目录并入 XDG 目标，被替换或丢弃的条目移入备份目录
  -h, --help    显示本帮助

依赖 Home 环境变量已生效（./apply.scm home 后重新登录）。
EOF
}

while [ $# -gt 0 ]; do
  case $1 in
    -a | --apply) MODE=apply ;;
    -h | --help)
      usage
      exit 0
      ;;
    *) die "未知参数: $1（--help 查看用法）" ;;
  esac
  shift
done

if [ "$(id -u)" -eq 0 ]; then
  die "不要以 root 运行，迁移对象是 $HOME"
fi
[ -d "$HOME" ] || die "$HOME 不存在"

exists() { [ -e "$1" ] || [ -L "$1" ]; }

is_empty_dir() { [ -d "$1" ] && [ ! -L "$1" ] && [ -z "$(ls -A "$1")" ]; }

report() {
  COUNT=$((COUNT + 1))
  printf '%-6s %-28s %s\n' "$1" "${2#"$HOME"/}" "$3"
}

note() {
  printf '%-6s %-28s %s\n' "$1" "${2#"$HOME"/}" "$3"
}

backup() {
  local src=$1 rel dest
  exists "$src" || return 0
  rel=${src#"$HOME"/}
  dest=$BACKUP_ROOT/$rel
  mkdir -p "$(dirname "$dest")"
  mv -- "$src" "$dest"
}

# 目标不存在时整体移动；目标已存在时按文件名合并，同名文件以修改时间较新的为准。
migrate() {
  local src=$1 dst=$2
  exists "$src" || return 0
  # 源是指向目标的软链时只清理链接，避免复制或移动目标自身；目标为软链时按其解析结果比较
  if [ -L "$src" ] && exists "$dst" && [ "$(readlink -f "$src")" = "$(readlink -f "$dst")" ]; then
    report "清理" "$src" "已是指向 ${dst#"$HOME"/} 的软链"
    if [ "$MODE" = apply ]; then backup "$src"; fi
    return 0
  fi
  # 目标为指向源的软链时先清理目标，再迁移源；保留原指向关系会覆盖源内容
  if [ -L "$dst" ] && exists "$src" && [ "$(readlink -f "$dst")" = "$(readlink -f "$src")" ]; then
    report "清理" "$dst" "已是指向源目录的软链"
    if [ "$MODE" = apply ]; then backup "$dst"; fi
  fi
  if is_empty_dir "$src"; then
    report "丢弃" "$src" "空目录"
    if [ "$MODE" = apply ]; then backup "$src"; fi
    return 0
  fi
  if exists "$dst"; then
    report "并入" "$src" "$dst"
    if [ "$MODE" = apply ]; then
      if [ -d "$src" ]; then
        mkdir -p "$dst"
        cp -a -u -- "$src/." "$dst/"
      fi
      backup "$src"
    fi
  else
    report "移动" "$src" "$dst"
    if [ "$MODE" = apply ]; then
      mkdir -p "$(dirname "$dst")"
      mv -- "$src" "$dst"
    fi
  fi
}

# 只补目标缺失的顶层条目，不覆盖 XDG 侧已有内容；同名目录按内容合并，随后把源移入备份。
merge_missing() {
  local src=$1 dst=$2
  exists "$src" || return 0
  report "并入" "$src" "$dst（只补缺）"
  if [ "$MODE" = apply ]; then
    mkdir -p "$dst"
    local entry base target
    for entry in "$src"/* "$src"/.[!.]* "$src"/..?*; do
      [ -e "$entry" ] || [ -L "$entry" ] || continue
      base=${entry##*/}
      target=$dst/$base
      if [ -e "$target" ] || [ -L "$target" ]; then
        if [ -d "$entry" ] && [ ! -L "$entry" ] && [ -d "$target" ] && [ ! -L "$target" ]; then
          cp -a -n -- "$entry/." "$target/"
        fi
      else
        cp -a -n -- "$entry" "$target"
      fi
    done
    backup "$src"
  fi
}

retire() {
  local src=$1 reason=$2
  exists "$src" || return 0
  report "清理" "$src" "$reason"
  if [ "$MODE" = apply ]; then backup "$src"; fi
}

# 被 XDG 侧同名文件接管后，$HOME 顶层这份就是死文件；接管者缺失时不动它。
retire_if_shadowed() {
  local src=$1 counterpart=$2
  exists "$src" || return 0
  if exists "$counterpart"; then
    retire "$src" "已由 ${counterpart#"$HOME"/} 接管"
  else
    note "保留" "$src" "缺少 ${counterpart#"$HOME"/}，跳过"
  fi
}

check_var() {
  local var=$1 want=$2 got
  got=$(printenv "$var" || true)
  if [ -z "$got" ]; then
    warn "$var 未设置，应用会继续写回 \$HOME（先 ./apply.scm home 并重新登录）"
  elif [ "$got" != "$want" ]; then
    warn "$var=$got 与迁移目标 $want 不一致，按迁移目标执行"
  fi
}

plan_moves() {
  check_var CARGO_HOME "$xdg_data/cargo"
  check_var CC_SAFETY_NET_AUDIT_HOME "$xdg_state"
  check_var CC_SAFETY_NET_HOME "$xdg_config/cc-safety-net"
  check_var CLAUDE_CONFIG_DIR "$xdg_config/claude"
  check_var CODEX_HOME "$xdg_config/codex"
  check_var CUA_DRIVER_RS_HOME "$xdg_config/cua-driver"
  check_var DSH_LAYERFS_FOLDER "$xdg_data/layerfs"
  check_var GNUPGHOME "$xdg_data/gnupg"
  check_var GRADLE_USER_HOME "$xdg_data/gradle"
  check_var IPYTHONDIR "$xdg_config/ipython"
  check_var JUPYTER_DATA_DIR "$xdg_data/jupyter"
  check_var LAYERFS_ROOT "$xdg_data/layerfs"
  check_var MYSQL_HISTFILE "$xdg_state/mysql_history"
  check_var PUB_CACHE "$xdg_cache/pub"
  check_var RUSTUP_HOME "$xdg_data/rustup"

  migrate "$HOME/.cc-safety-net/logs" "$xdg_state/.cc-safety-net/logs"
  migrate "$HOME/.cc-safety-net" "$xdg_config/cc-safety-net"
  migrate "$HOME/.claude" "$xdg_config/claude"
  # .codex 曾与 .config/codex 并行写入，旧路径较新的 state 库不能覆盖 XDG 侧现有库，只补缺。
  merge_missing "$HOME/.codex" "$xdg_config/codex"
  migrate "$HOME/.gnupg" "$xdg_data/gnupg"
  migrate "$HOME/.gradle" "$xdg_data/gradle"
  migrate "$HOME/.ipython" "$xdg_config/ipython"
  migrate "$HOME/.java/.userPrefs" "$xdg_config/java/.java/.userPrefs"
  migrate "$HOME/.jupyter" "$xdg_config/jupyter"
  migrate "$HOME/.layerfs" "$xdg_data/layerfs"
  migrate "$HOME/.mysql_history" "$xdg_state/mysql_history"
  migrate "$HOME/.pki" "$xdg_data/pki"
  migrate "$HOME/.pub-cache" "$xdg_cache/pub"
  migrate "$HOME/.putty" "$xdg_config/putty"

  # .pi 旧布局把配置根嵌在 agent/ 下，直接并会并成 .config/pi/agent。
  # agent/ 子目录缺失时 .pi 里可能只有无关内容，跳过而不是 cp 一个不存在目录报错终止。
  if exists "$HOME/.pi" && [ ! -d "$HOME/.pi/agent" ]; then
    note "跳过" "$HOME/.pi" "缺少 agent/ 子目录，不符合旧 pi 布局，请人工确认"
  elif exists "$HOME/.pi"; then
    report "并入" "$HOME/.pi/agent" "$xdg_config/pi（只补缺）"
    if [ "$MODE" = apply ]; then
      mkdir -p "$xdg_config/pi"
      cp -a -n -- "$HOME/.pi/agent/." "$xdg_config/pi/"
      backup "$HOME/.pi"
    fi
  fi
  migrate "$HOME/.rustup" "$xdg_data/rustup"
  migrate "$HOME/.wget-hsts" "$xdg_cache/wget-hsts"

  retire_if_shadowed "$HOME/.claude.json" "$xdg_config/claude/.claude.json"
  retire_if_shadowed "$HOME/.gitconfig" "$xdg_config/git/config"
  retire_if_shadowed "$HOME/.gitignore" "$xdg_config/git/ignore"
  retire_if_shadowed "$HOME/.atuin" "$xdg_data/atuin"

  plan_cargo
}

# 只有 registry 值得合并；bin/ 是 rustup 代理软链，会顶掉 $CARGO_HOME/bin 里的真实 cargo。
plan_cargo() {
  exists "$HOME/.cargo" || return 0
  migrate "$HOME/.cargo/registry" "$xdg_data/cargo/registry"
  if [ -f "$HOME/.cargo/bin/rustup" ]; then
    migrate "$HOME/.cargo/bin/rustup" "$xdg_data/cargo/bin/rustup"
  fi
  retire "$HOME/.cargo/bin" "rustup 代理软链，目标目录已有真实 cargo"
  retire "$HOME/.cargo/env" "rustup 生成的 PATH 脚本，指向旧路径"
  retire "$HOME/.cargo/env.fish" "同上"
  retire "$HOME/.cargo/.global-cache" "cargo 缓存锁文件，目标目录已有"
  retire "$HOME/.cargo/.package-cache" "同上"
  retire "$HOME/.cargo/.package-cache-mutate" "同上"
  if exists "$HOME/.cargo"; then
    report "清理" "$HOME/.cargo" "内容已分别并入 $xdg_data/cargo 与备份"
    if [ "$MODE" = apply ]; then rmdir "$HOME/.cargo" 2>/dev/null || true; fi
  fi
}

plan_cleanup() {
  retire "$HOME/.claude.json.lock" "配置目录接管后的残留锁文件"
  retire "$HOME/.zcompdump" "zsh 完成缓存，compinit 下次运行会重建"
  retire "$HOME/.dbus" "dbus-launch 在无 XDG_RUNTIME_DIR 时的残留"
  retire "$HOME/.eclipse" "Eclipse 未安装，只剩配置缓存"
  retire "$HOME/.duckdb" "空目录，DuckDB 未安装"
  retire "$HOME/.dbx" "空目录"
  retire "$HOME/.cindy" "空目录，Cindy 状态在 .config/Cindy"
  if [ -L "$HOME/.stow-package" ] && [ ! -e "$HOME/.stow-package" ]; then
    retire "$HOME/.stow-package" "指向已迁走仓库的悬空软链"
  fi
  retire "$HOME/cache" "空目录，来源不明"
  retire "$HOME/config" "空目录，来源不明"
  retire "$HOME/data" "空目录，来源不明"
}

# rustup 目录挪走后，~/.local/bin 里指向旧路径的软链会悬空。
repoint_rustup_links() {
  local old=$HOME/.rustup new=$xdg_data/rustup link target
  if [ "$old" = "$new" ] || [ ! -d "$HOME/.local/bin" ]; then
    return 0
  fi
  if [ ! -d "$old" ] && [ ! -d "$new" ]; then
    return 0
  fi
  for link in "$HOME/.local/bin"/*; do
    [ -L "$link" ] || continue
    target=$(readlink "$link")
    case $target in
      "$old"/*)
        report "改链" "$link" "${new}${target#"$old"}"
        if [ "$MODE" = apply ]; then
          ln -sfn -- "${new}${target#"$old"}" "$link"
        fi
        ;;
    esac
  done
}

plan_keep() {
  cat <<'EOF'

以下条目上游写死 $HOME 或不提供开关，脚本不动它们：
  .android         adb 不读 ANDROID_USER_HOME，始终写 $HOME/.android/adbkey
  .var             Flatpak 的每应用数据，flatpak 无重定位开关
  .gemini          Antigravity CLI 硬编码 $HOME/.gemini，无环境变量开关
  .zcode           ZCODE_DATA_BASE_DIR 只改数据根，AGENTS.md 另写死 $HOME
  .cua-driver      配置与 version_check 写死 $HOME，CUA_DRIVER_RS_HOME 只覆盖部分子树
  .mozilla         Firefox 原生消息宿主清单
  .java            JDK 字体缓存，路径由 user.home 决定（.userPrefs 已走 _JAVA_OPTIONS）
  .dartServer      Dart 分析服务器缓存
  .dart-tool       Flutter/Dart 遥测与配置
  .minecraft       Astral Sorcery 等模组直接写 $HOME
  .i18nupdatemod   I18nUpdateMod 语言包缓存
  .qoder-cn        Qoder 数据目录
  .codebuddy       CodeBuddy 日志与诊断
  .cromma-bees     crommacode 账户与缓存
  .eta             Eta 客户端数据
  .orca            Orca 的 agent 钩子
  .officecli       officecli 配置
  .mylogin.cnf     MariaDB 客户端写死 $HOME，无环境变量开关
  .authinfo.gpg    Emacs auth-sources 默认路径
  .sys1og.conf     来源不明的二进制小文件，人工确认后再删
  .Xdefaults       Guix 的 %default-xdefaults 部署位
  .guile           Guile 交互式 init 文件，固定 $HOME
  .face / .ssh     AccountsService 头像与 OpenSSH 目录
  .bashrc / .zshrc / .profile   shell 启动文件
  wps-migration-20261201/       迁移留档，人工确认后归档到 Documents
EOF
}

printf 'XDG 迁移（%s）\n\n' "$([ "$MODE" = apply ] && echo 执行 || echo 试运行)"
plan_moves
repoint_rustup_links
plan_cleanup
plan_keep

if [ "$COUNT" -eq 0 ]; then
  printf '\n没有待处理条目。\n'
  exit 0
fi
if [ "$MODE" = apply ]; then
  printf '\n完成 %d 项，备份在 %s\n' "$COUNT" "$BACKUP_ROOT"
else
  printf '\n计划 %d 项。确认后加 --apply 执行。\n' "$COUNT"
fi
