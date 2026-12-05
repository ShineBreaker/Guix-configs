#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
# SPDX-License-Identifier: MIT

# 从仓库根运行。部署委派 apply.scm；tangle 只处理历史 Org 存档。
# 文档：docs/operations/emergency-blue.md

set -euo pipefail

CONFIG_ORG="source/config.org"
CONFIG_SCM="tmp/config.scm"
CHANNEL_LOCK="source/channel.lock"
INFO_SCM="source/information.scm"

DRY_RUN=0
ASSUME_YES=0

die() {
  echo "emergency-blue: 错误: $*" >&2
  exit 1
}

# %q 转义使输出可直接复制到 shell 重放
echo_cmd() {
  printf '>> 将执行:'
  printf ' %q' "$@"
  printf '\n'
}

# 所有 guix 调用都经此处：应急时用户必须看清在跑什么
run_cmd() {
  echo_cmd "$@"
  "$@"
}

# sudo 命令先确认；-y 跳过。stdin 不可读一律视为取消，绝不默认放行。
confirm_or_die() {
  local reply
  ((ASSUME_YES)) && return 0
  read -r -p "确认执行以上命令？[y/N] " reply || die "无法读取确认输入（stdin 已关闭），已取消"
  [[ "$reply" == "y" || "$reply" == "Y" ]] || die "已取消"
}

# --- tangle ---------------------------------------------------------------

# information.scm 经 noweb <<ref>> 进入 tangle 产物，mtime 必须一并比较
config_is_fresh() {
  [[ -f "$CONFIG_SCM" ]] || return 1
  local src
  for src in "$CONFIG_ORG" "$INFO_SCM"; do
    [[ -f "$src" ]] || continue
    [[ "$CONFIG_SCM" -ot "$src" ]] && return 1
  done
  return 0
}

# 与 blue 同款 tangle 命令。env -u 清掉五个 EMACS* 变量，防止用户 emacs
# 的环境干扰新进程（同 blueprint.scm）。
do_tangle() {
  mkdir -p tmp
  run_cmd env \
    -u EMACSLOADPATH -u EMACSDATA -u EMACSDOC -u EMACSPATH -u INSIDE_EMACS \
    guix time-machine "--channels=$CHANNEL_LOCK" -- \
    shell emacs-minimal -- \
    emacs --quick --batch -l org \
    --eval "(require 'ob-tangle)" \
    --eval "(org-babel-tangle-file \"$CONFIG_ORG\")"
  [[ -f "$CONFIG_SCM" ]] || die "tangle 未产出 $CONFIG_SCM，请检查 $CONFIG_ORG 的 :tangle 头。"
}

ensure_config() {
  if config_is_fresh; then
    echo ">> 复用现有 $CONFIG_SCM（新于源文件，跳过 tangle）"
  else
    echo ">> $CONFIG_SCM 缺失或已过期，开始 tangle（首次会经 guix 下载 emacs-minimal）..."
    do_tangle
  fi
}

# --- 括号平衡检查 -----------------------------------------------------------

# 整文件的括号检查只作初筛；语义错误由 Guix 构建检查。
paren_check() {
  local file="$1"
  [[ -f "$file" ]] || die "括号检查目标不存在: $file"
  awk -v f="$file" '
		{
			n = length($0)
			for (i = 1; i <= n; i++) {
				c = substr($0, i, 1)
				if (instr) {
					if (esc) { esc = 0 }
					else if (c == "\\") { esc = 1 }
					else if (c == "\"") { instr = 0 }
					continue
				}
				if (incom) continue
				if (c == "\"") { instr = 1; esc = 0 }
				else if (c == ";") { incom = 1 }
				else if (c == "(" || c == "[") { stack = stack c }
				else if (c == ")") {
					if (stack == "" || substr(stack, length(stack), 1) != "(") { bad = 1; exit }
					stack = substr(stack, 1, length(stack) - 1)
				}
				else if (c == "]") {
					if (stack == "" || substr(stack, length(stack), 1) != "[") { bad = 1; exit }
					stack = substr(stack, 1, length(stack) - 1)
				}
			}
			incom = 0
		}
		END {
			if (bad) { printf "[ERROR] %s: 括号类型错配 ([ 配 ) 或 ( 配 ])\n", f; exit 1 }
			if (instr) { printf "[ERROR] %s: 字符串未闭合\n", f; exit 1 }
			if (stack != "") { printf "[ERROR] %s: 不平衡（%d 个括号未闭合）\n", f, length(stack); exit 1 }
			printf "[OK] %s: 括号平衡\n", f
			exit 0
		}
	' "$file"
}

# 预估与实际部署刻意分开；init 没有 Guix 预估动作，检查 system 构建即可。
apply_entry() {
  local layer="$1"; shift
  [[ -x ./apply.scm ]] || die "请进入完整配置仓库的根目录。"
  if ((DRY_RUN)); then
    exec ./apply.scm dry-run "$layer"
  fi
  if [[ "$layer" == system ]]; then
    ./apply.scm --print "$@"
    confirm_or_die
  fi
  exec ./apply.scm "$@"
}

# --- 使用帮助 ---------------------------------------------------------------

usage() {
  cat <<'EOF'
emergency-blue.sh：在配置仓库内运行的救援入口

用法: ./tools/emergency-blue.sh [--dry-run] [-y] <子命令> [参数]

子命令:
  tangle            生成/复用 tmp/config.scm（新于源文件则复用，强制重编删掉 tmp/ 即可）
  home              应用 Guix Home 配置（无需 sudo）
  rebuild           应用 Guix System 配置（需要 sudo，执行前确认；-y 跳过确认）
  init /mnt         将系统安装到已挂载的 /mnt（需要 root）
  check [FILE...]   括号平衡检查（默认 config.scm）
  help              打印本帮助

全局选项:
  --dry-run         reconfigure/init 降级为 build --dry-run（只验证不写入）
  -y, --yes         跳过 sudo 命令的执行确认

所有 guix 调用均锁定 source/channel.lock 频道。详细文档:
docs/operations/emergency-blue.md（含 blue 彻底不可用时的纯手动命令序列）
EOF
}

# --- 参数解析与入口 -----------------------------------------------------------

main() {
  local subcommand="" sub_args=() arg
  while (($# > 0)); do
    arg="$1"
    shift
    case "$arg" in
      --dry-run) DRY_RUN=1 ;;
      -y | --yes) ASSUME_YES=1 ;;
      -h | --help)
        usage
        exit 0
        ;;
      -*) die "未知选项: $arg（见 --help）" ;;
      *)
        if [[ -z "$subcommand" ]]; then
          subcommand="$arg"
        else
          sub_args+=("$arg")
        fi
        ;;
    esac
  done

  [[ -n "$subcommand" ]] || {
    usage
    exit 1
  }

  case "$subcommand" in
    tangle)
      [[ -f "$CONFIG_ORG" && -s "$CHANNEL_LOCK" ]] || die "缺少历史 Org 存档或频道锁。"
      ensure_config
      paren_check "$CONFIG_SCM"
      ;;
    home|rebuild)
      ((${#sub_args[@]} == 0)) || die "多余的部署参数。"
      if [[ "$subcommand" == home ]]; then apply_entry home home; else apply_entry system reconfigure; fi
      ;;
    init)
      [[ ${#sub_args[@]} == 1 && ${sub_args[0]} == /mnt ]] || die "需要明确指定 init /mnt。"
      apply_entry system init /mnt
      ;;
    check)
      if ((${#sub_args[@]})); then
        local f
        for f in "${sub_args[@]}"; do
          paren_check "$f"
        done
      else
        paren_check config.scm
      fi
      ;;
    help) usage ;;
    *) die "未知子命令: $subcommand（见 --help）" ;;
  esac
}

main "$@"
