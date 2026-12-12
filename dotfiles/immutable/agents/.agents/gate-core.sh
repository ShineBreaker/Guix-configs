#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
#
# SPDX-License-Identifier: MIT

# gate-core.sh — zcode / pi / DSH 三端共享的 gate 决策核
# （单一真相源，适配器只做协议转换）。CLI、行协议、环境变量与安全不变量
# 全部定义于 docs/scripts/agents/gate-core.md；修改匹配逻辑前必读其
# §设计决策与不变量——头部逐条不变量对应实现处均有一行指引注释。
#
# 速览（细节见文档）：
#   gate-core.sh bash <cmd>    Bash 命令判定
#   gate-core.sh edit <file>   写入判定（待检内容读 stdin）
#   stdout: TYPE<TAB>payload（BLOCK/SENSITIVE/AUTO_ALLOW/REWRITTEN/NOTES/REDIRECT/HINT；核不发 RM_HINT）
#   决策退出码恒 0；GATE_CWD 定位 anchors 层级（默认 $PWD）；
#   GATE_NO_WRITE_TOOLS=1 无写工具会话输出降级；人工总开关
#   /run/agent-gate.off 存在即静默放行（固定路径，不认改道）。
set -uo pipefail
# 不用 -e：单个检查工具异常（如 jq 输出非预期）不应中断后续检查

SELF="$(readlink -f "$0" 2>/dev/null || printf '%s' "$0")"
LIB_DIR="$(dirname "$SELF")"
# shellcheck disable=SC2016 # JSON 字面量
DEFAULT_MERGED='{"frozen_commands":["sudo"],"frozen_command_args":{},"frozen_paths":[],"frozen_globs":[],"interactive_commands":[],"bare_repl_commands":[],"sensitive_patterns":[],"redirect_conventions":{},"rewrite":{},"path_hints":{},"builtin_rewrite":true,"human_only_actions":[],"anchor_measurements":[]}'

# 灾难级内置冻结：不来自 anchors.json，任何规则源都关不掉
# （gate-core.md 不变量 23）。磁盘格式化与全局不可逆的递归删除不该交给
# 可配置层——规则源写坏、整个被删、或被项目层放宽时，这几条必须仍然生效。
# 数据层可以继续往上加更严的规则，但改不掉这里的基线。
GATE_CATASTROPHIC_FROZEN="mkfs
mkfs.ext2
mkfs.ext3
mkfs.ext4
mkfs.btrfs
mkfs.vfat
mkfs.fat
mkfs.xfs
mkfs.f2fs
mkfs.ntfs
wipefs
blkdiscard"
GATE_CATASTROPHIC_RM='^[^[:space:]]*rm[[:space:]](.*[[:space:]])?(-[a-zA-Z]*[rR][a-zA-Z]*|--recursive)([[:space:]]|$)(.*[[:space:]])?(/|~([[:space:]]|$)|[$]HOME([[:space:]]|$)|[.]git|/etc|/usr|/boot|/var/lib|/var/log|/gnu/store|/nix/store|[*])([/[:space:]]|$)'
GATE_CATASTROPHIC_DD='[[:space:]]+of=([^[:space:]]*)(/dev/|/etc/|/boot/|/gnu/store|/nix/store)'
GATE_CATASTROPHIC_ARGS="$(printf 'rm\t%s\ndd\t%s\n' "$GATE_CATASTROPHIC_RM" "$GATE_CATASTROPHIC_DD")"

# lib 定位：部署位置优先——home-dotfiles 把各文件复制成独立 store 项，
# 同目录查找在部署形态必然落空（不变量见 gate-core.md §部署形态约束）。
ANCHORS_LIB=""
for candidate in "$HOME/.agents/anchors-lib.sh" "$LIB_DIR/anchors-lib.sh"; do
	if [[ -f "$candidate" ]]; then
		ANCHORS_LIB="$candidate"
		break
	fi
done
# shellcheck disable=SC1090 # lib 路径运行时定位（部署位置优先、同目录兜底）
if [[ -z "$ANCHORS_LIB" ]] || ! source "$ANCHORS_LIB" 2>/dev/null; then
	MERGED="$DEFAULT_MERGED"
else
	MERGED="$(load_merged_anchors "${GATE_CWD:-$PWD}" 2>/dev/null || printf '%s' "$DEFAULT_MERGED")"
fi

# 人工总开关：固定路径，不接受环境变量改道（gate-core.md §设计决策与不变量）
GATE_PAUSE_FILE="/run/agent-gate.off"

# 无写工具会话标记（DSH gate.js 置位）：只做输出降级，不制造放行
# （BLOCK 不附 ALT、interactive 去工具引导、软提示抑制——gate-core.md）。
NO_WRITE_TOOLS="${GATE_NO_WRITE_TOOLS:-0}"

emit() {
	local payload="${2//$'\n'/ }"
	printf '%s\t%s\n' "$1" "$payload"
}

# 软提示防抖：同一 key 在 TTL 秒内只发一次。偏好类提示（guix shell 推荐
# 一类）高频出现时，逐条提示会把有用信息淹没，故用状态文件节流。
# 状态目录随 XDG_STATE_HOME / HOME 走，测试用临时 HOME 即天然隔离；
# 写失败时照常发提示（宁可多提示，不可吞掉）。
GATE_STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/agent-gate"
emit_throttled() { # $1=key $2=payload $3=ttl(秒，默认 1800)
	local key="$1" payload="$2" ttl="${3:-1800}"
	local f="$GATE_STATE_DIR/hint.$key" now last
	now="$(date +%s 2>/dev/null || printf 0)"
	last="$(cat "$f" 2>/dev/null || printf 0)"
	[[ "$last" =~ ^[0-9]+$ ]] || last=0
	((now - last < ttl)) && return 0
	mkdir -p "$GATE_STATE_DIR" 2>/dev/null && printf '%s' "$now" >"$f" 2>/dev/null
	emit REDIRECT "$payload"
}

# ─── 词法工具 ────────────────────────────────────────────────────────────────

# shellcheck disable=SC2016 # sed 程序文本含 $，须单引号防展开
sed_escape_re() { printf '%s' "$1" | sed 's/[.[\*^$()+?{|\\]/\\&/g'; }
sed_escape_repl() { printf '%s' "$1" | sed 's/[&\\]/\\&/g'; }

trim() {
	local s="$1"
	s="${s#"${s%%[![:space:]]*}"}"
	s="${s%"${s##*[![:space:]]}"}"
	printf '%s' "$s"
}

# 片段流切分：按命令边界（; & | ( ) `、独立的 ` -- `、换行）切片并压缩空白。
# 引号感知：引号内的分隔符不切分、内容原样保留——参数与字符串里的冻结词
# 因此不再成为片段首词（gate-core.md 不变量 1）。
# heredoc 按消费者分流：只有 shell 解释器（sh/bash/zsh/dash/ash/fish）的正文
# 会被执行，保留进片段流；python/node 等其它解释器的正文是数据，剔除
# （不变量 4）。
_cmd_segments() {
	awk '
    function emit(s) {
      gsub(/[[:space:]][[:space:]]*/, " ", s)
      sub(/^[[:space:]]+/, "", s)
      sub(/[[:space:]]+$/, "", s)
      if (s != "") out[++nout] = s
    }
    # 引号状态跨行持续：多行引号（`guile -c '…\n…'`）内的分隔符不切分
    function split_line(line,   i, c, n) {
      n = length(line)
      for (i = 1; i <= n; i++) {
        c = substr(line, i, 1)
        if (gq != "") {
          gbuf = gbuf c
          if (c == gq) gq = ""
          continue
        }
        if (c == "\047" || c == "\"") { gq = c; gbuf = gbuf c; continue }
        if (c == "\\") { gbuf = gbuf c substr(line, i+1, 1); i++; continue }
        if (c ~ /[;&|()`]/) { emit(gbuf); gbuf = ""; continue }
        gbuf = gbuf c
      }
      # 引号未闭合时把本行并入下一行，末尾补空格保持词边界
      if (gq != "") { gbuf = gbuf " "; return }
      emit(gbuf); gbuf = ""
    }
    indelim != "" {
      if ($0 ~ "^[[:space:]]*" indelim "[[:space:]]*$") { indelim = ""; hdrcmd = ""; next }
      if (hdrcmd ~ /^(sh|bash|zsh|dash|ash|fish)$/) split_line($0)
      next
    }
    {
      if (match($0, /<<-?[[:space:]]*("[^"]+"|\047[^\047]+\047|[A-Za-z_][A-Za-z0-9_]*)/)) {
        d = substr($0, RSTART, RLENGTH)
        sub(/^<<-?[[:space:]]*/, "", d)
        gsub(/^["\047]|["\047]$/, "", d)
        indelim = d
        # 消费者取 `<<` 前最后一个非标志词
        hdrcmd = substr($0, 1, RSTART - 1)
        sub(/[[:space:]]+$/, "", hdrcmd)
        ntok = split(hdrcmd, toks, /[[:space:]]+/)
        hdrcmd = ""
        for (k = ntok; k >= 1; k--) {
          if (toks[k] !~ /^-/) { hdrcmd = toks[k]; break }
        }
        sub(/.*\//, "", hdrcmd)
        # `cat <<X | bash`：正文经管道交 shell 执行，同样保留
        htail = substr($0, RSTART + RLENGTH)
        if (htail ~ /^[[:space:]]*[|;&][[:space:]]*(sh|bash|zsh|dash|ash|fish)([[:space:]]|$)/)
          hdrcmd = "bash"
      }
      split_line($0)
    }
    END { for (i = 1; i <= nout; i++) print out[i] }
  '
}

# ─── 自杀式进程匹配（pkill/killall/kill）─────────────────────────────────────
#
# agent 的 Bash 工具用 `bash -c '<整条命令文本>'` 承载调用，因此
# `pkill -f <模式>` 的承载 shell 命令行里必然包含模式本身，执行即匹配
# 到自身并自杀。这是结构性的，不是手滑——判据因此可以静态化：模式本身
# 是扩展正则，模拟承载命令行跑一遍就能确认（gate-core.md 不变量 24）。
#
# 只拦确证会命中当前 shell 的形态，安全写法照常放行：
#   pkill -f '[f]oo' / '^/path' / -x   不会匹配承载命令行
#   echo/grep 里的文本                 不是命令位置
#   pattern 含 $ 或反引号              运行时才展开，静态不可知

_selfkill_is_shell() {
	case "${1##*/}" in
	sh | bash | zsh | dash | ash | fish) return 0 ;;
	esac
	return 1
}

_selfkill_is_wrapper() {
	case "${1##*/}" in
	sh | bash | zsh | dash | ash | fish | env | nohup | xargs | ssh | parallel | \
		exec | timeout | nice | stdbuf | command | builtin | time)
		return 0
		;;
	esac
	return 1
}

# 引号感知词法切分：每行一个去引号 token。单引号内原样保留（含反斜杠），
# 双引号内只还原 bash 会吃掉的转义（$ ` " \），引号外反斜杠转义下一个字符。
_selfkill_tokens() {
	awk '
    {
      s = $0; n = length(s); out = ""; q = ""
      for (i = 1; i <= n; i++) {
        c = substr(s, i, 1)
        if (q == "\047") { if (c == "\047") q = ""; else out = out c; continue }
        if (q == "\"") {
          if (c == "\"") { q = ""; continue }
          if (c == "\\" && i < n) {
            i++; d = substr(s, i, 1)
            if (d ~ /[$`"\\]/) out = out d; else out = out "\\" d
            continue
          }
          out = out c; continue
        }
        if (c == "\047" || c == "\"") { q = c; continue }
        if (c == "\\" && i < n) { i++; out = out substr(s, i, 1); continue }
        if (c == " " || c == "\t") { if (out != "") { print out; out = "" }; continue }
        out = out c
      }
      if (out != "") print out
    }'
}

# shell -c 载荷再切一次词：`sh -c 'pkill -f foo'` 的 pkill 因此回到命令
# 位置；`bash -c 'echo pkill …'` 仍被 echo 挡住。
_selfkill_expand() {
	local -a t=("$@")
	local i=0 w b o f loader
	while ((i < ${#t[@]})); do
		w="${t[$i]}"
		b="${w##*/}"
		printf '%s\n' "$w"
		((i++))
		_selfkill_is_shell "$b" || continue
		while ((i < ${#t[@]})); do
			o="${t[$i]}"
			if [[ "$o" == "--" ]]; then
				printf '%s\n' "$o"
				((i++))
				break
			fi
			if [[ "$o" == -* && "$o" != --* ]]; then
				printf '%s\n' "$o"
				((i++))
				f="${o#-}"
				if [[ "$f" == *c* ]]; then
					loader="${t[$i]:-}"
					if [[ -n "$loader" ]]; then
						printf '%s\n' "$loader" | _selfkill_tokens
						((i++))
					fi
				fi
				continue
			fi
			break
		done
	done
}

# 命令位置：pkill/kill 前面只允许包装器、包装器选项/数值、env 赋值与 shell
# 关键字（if/then/do 一类）；echo/grep/脚本名因此不会把文本误当命令。
_selfkill_cmd_index() {
	local -a t=("$@")
	local i j p ok
	for ((i = 0; i < ${#t[@]}; i++)); do
		case "${t[$i]##*/}" in
		pkill | killall | kill) ;;
		*) continue ;;
		esac
		# command -v pkill 是查询，不是执行
		if [[ "${t[0]##*/}" == "command" && "${t[1]:-}" == -[vV] ]]; then
			return 1
		fi
		ok=1
		for ((j = 0; j < i; j++)); do
			p="${t[$j]}"
			if _selfkill_is_wrapper "$p"; then continue; fi
			case "$p" in
			if | then | else | elif | while | until | do | '!' | '{' | '}') continue ;;
			esac
			if [[ "$p" == -* || "$p" =~ ^[0-9]+([.][0-9]+)?$ || "$p" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; then
				continue
			fi
			ok=0
			break
		done
		if ((ok)); then
			printf '%s' "$i"
			return 0
		fi
		return 1
	done
	return 1
}

# pkill：-f 按完整命令行匹配，模拟承载命令行（bash -c <命令>）跑一遍
# 模式；无 -f 按进程名匹配，只查 shell 名。`-x -f` 要求完整命令行完全
# 相等，承载命令行必带 shell 前缀，不会自匹配，直接放行。
_selfkill_pkill() { # $1=整条命令文本，其余=pkill 参数
	local cmd="$1"
	shift
	local -a a=("$@")
	local full=0 exact=0 icase=0 pat="" sig="" i=0 x f
	while ((i < ${#a[@]})); do
		x="${a[$i]}"
		if [[ "$x" == "--" ]]; then
			((i++))
			((i < ${#a[@]})) && pat="${a[$i]}"
			break
		fi
		if [[ "$x" == --* ]]; then
			case "$x" in
			--full) full=1 ;;
			--exact) exact=1 ;;
			--ignore-case) icase=1 ;;
			--signal)
				sig="${a[$((i + 1))]:-}"
				((i++))
				;;
			--signal=*) sig="${x#--signal=}" ;;
			--euid | --uid | --pgroup | --group | --parent | --session | --terminal | --ns | --nslist)
				((i++))
				;;
			esac
			((i++))
			continue
		fi
		if [[ "$x" == -* && "$x" != "-" ]]; then
			f="${x#-}"
			if [[ "$f" =~ ^[0-9]+$ || "$f" =~ ^[A-Z][A-Z0-9]*$ ]]; then
				sig="$f"
			else
				[[ "$f" == *f* ]] && full=1
				[[ "$f" == *x* ]] && exact=1
				[[ "$f" == *i* ]] && icase=1
				case "$f" in
				s) sig="${a[$((i + 1))]:-}"; ((i++)) ;;
				u | U | g | G | P | t) ((i++)) ;;
				esac
			fi
			((i++))
			continue
		fi
		pat="$x"
		break
	done
	[[ -n "$pat" ]] || return 1
	# 信号 0 只探测，不发送
	[[ "$sig" == "0" || "$sig" == "SIG0" ]] && return 1
	# 运行时展开的模式静态不可知，不猜
	[[ "$pat" == *'$'* || "$pat" == *'`'* ]] && return 1
	local -a gf=(-qE)
	((icase)) && gf=(-qiE)
	if ((full)); then
		((exact)) && return 1
		local sim
		sim="bash -c $(printf '%s' "$cmd" | tr '\n' ' ')"
		if LC_ALL=C grep "${gf[@]}" -- "$pat" <<<"$sim"; then
			emit BLOCK 'pkill -f 的模式会匹配承载本命令的 shell（bash -c 的命令行包含整条命令文本），执行即自杀。改用 pgrep -af 确认 PID 后 kill <pid>；或把模式写成不会匹配自身的形态（[f]oo、^/usr/bin/foo 一类）。'
			return 0
		fi
	else
		local s
		for s in bash sh zsh dash ash fish ksh; do
			if ((exact)); then
				if LC_ALL=C grep "${gf[@]}" -x -- "$pat" <<<"$s"; then
					emit BLOCK 'pkill 的模式会精确匹配当前 shell 的进程名，执行即自杀。请对具体服务用精确进程名，或 pgrep 确认 PID 后 kill <pid>。'
					return 0
				fi
			elif LC_ALL=C grep "${gf[@]}" -- "$pat" <<<"$s"; then
				emit BLOCK 'pkill 的模式会匹配当前 shell 的进程名（bash/sh 一类），执行即自杀。请对具体服务用精确进程名，或 pgrep 确认 PID 后 kill <pid>。'
				return 0
			fi
		done
	fi
	return 1
}

# killall：名称默认精确比较，-r 时按 ERE；只查 shell 名，具体服务名不受限。
_selfkill_killall() { # $1..=killall 参数
	local -a a=("$@") names=()
	local regex=0 icase=0 sig="" i=0 x f n s
	while ((i < ${#a[@]})); do
		x="${a[$i]}"
		if [[ "$x" == "--" ]]; then
			((i++))
			((i < ${#a[@]})) && names+=("${a[$i]}")
			break
		fi
		if [[ "$x" == --* ]]; then
			case "$x" in
			--regexp) regex=1 ;;
			--ignore-case) icase=1 ;;
			--signal)
				sig="${a[$((i + 1))]:-}"
				((i++))
				;;
			--signal=*) sig="${x#--signal=}" ;;
			--user | --context | --ns | --older-than | --younger-than)
				((i++))
				;;
			esac
			((i++))
			continue
		fi
		if [[ "$x" == -* && "$x" != "-" ]]; then
			f="${x#-}"
			if [[ "$f" =~ ^[0-9]+$ || "$f" =~ ^[A-Z][A-Z0-9]*$ ]]; then
				sig="$f"
			else
				[[ "$f" == *r* ]] && regex=1
				[[ "$f" == *i* ]] && icase=1
				case "$f" in
				s) sig="${a[$((i + 1))]:-}"; ((i++)) ;;
				u | Z | n | o | y) ((i++)) ;;
				esac
			fi
			((i++))
			continue
		fi
		names+=("$x")
		((i++))
	done
	# 信号 0 只探测，不发送
	[[ "$sig" == "0" || "$sig" == "SIG0" ]] && return 1
	((${#names[@]})) || return 1
	local -a gf=(-qE)
	((icase)) && gf=(-qiE)
	for n in "${names[@]}"; do
		for s in bash sh zsh dash ash fish ksh; do
			if ((regex)); then
				if LC_ALL=C grep "${gf[@]}" -- "$n" <<<"$s"; then
					emit BLOCK 'killall 的正则会匹配当前 shell 的进程名（bash/sh 一类），执行即自杀。请对具体服务用精确名称，或 pgrep 确认 PID 后 kill <pid>。'
					return 0
				fi
			elif ((icase)); then
				if [[ "${n,,}" == "${s,,}" ]]; then
					emit BLOCK 'killall 的名称会匹配当前 shell 的进程名（bash/sh 一类），执行即自杀。请对具体服务用精确名称，或 pgrep 确认 PID 后 kill <pid>。'
					return 0
				fi
			elif [[ "$n" == "$s" ]]; then
				emit BLOCK 'killall 的名称会匹配当前 shell 的进程名（bash/sh 一类），执行即自杀。请对具体服务用精确名称，或 pgrep 确认 PID 后 kill <pid>。'
				return 0
			fi
		done
	done
	return 1
}

# kill：只拦会命中当前 shell 的三种目标——0（当前进程组）、$$（当前
# shell）、-1（所有进程）。信号 0 只探测，具体 PID 一律放行。
_selfkill_kill() { # $1..=kill 参数
	local -a a=("$@") pids=()
	local sig="" sig_set=0 i=0 x f p
	while ((i < ${#a[@]})); do
		x="${a[$i]}"
		if [[ "$x" == "--" ]]; then
			((i++))
			((i < ${#a[@]})) && pids+=("${a[$i]}")
			break
		fi
		if [[ "$x" == "--signal" ]]; then
			sig="${a[$((i + 1))]:-}"
			sig_set=1
			((i += 2))
			continue
		fi
		if [[ "$x" == --signal=* ]]; then
			sig="${x#--signal=}"
			sig_set=1
			((i++))
			continue
		fi
		if [[ "$x" == -* && "$x" != "-" ]]; then
			f="${x#-}"
			# -l/-L 列出信号名，不发送任何信号
			if ((!sig_set)) && [[ "$f" == "l" || "$f" == "L" ]]; then
				return 1
			fi
			if ((!sig_set)) && [[ "$f" =~ ^[0-9]+$ || "$f" =~ ^[A-Z][A-Z0-9]*$ ]]; then
				sig="$f"
				sig_set=1
				((i++))
				continue
			fi
			if ((!sig_set)) && [[ "$f" == "s" || "$f" == "n" ]]; then
				sig="${a[$((i + 1))]:-}"
				sig_set=1
				((i += 2))
				continue
			fi
			# 已设信号后的 -N 是负 PID（kill -9 -1）
			if ((sig_set)) && [[ "$f" =~ ^[0-9]+$ ]]; then
				pids+=("-$f")
			fi
			((i++))
			continue
		fi
		pids+=("$x")
		((i++))
	done
	# 信号 0 只探测，不发送
	[[ "$sig" == "0" || "$sig" == "SIG0" ]] && return 1
	for p in "${pids[@]}"; do
		case "$p" in
		0)
			emit BLOCK 'kill 0 会向当前进程组发信号，组内包含承载本命令的 shell，执行即自杀。请对具体 PID 使用 kill <pid>。'
			return 0
			;;
		'$$')
			emit BLOCK 'kill $$ 直接杀死承载本命令的 shell。请对具体目标 PID 使用 kill <pid>。'
			return 0
			;;
		-1)
			emit BLOCK 'kill -1 会向所有进程发信号（包含本 shell），执行即自杀。请对具体 PID 使用 kill <pid>。'
			return 0
			;;
		esac
	done
	return 1
}

# 主判定：逐片段找命令位置上的进程杀手；命中即 emit BLOCK 并返回 0。
check_self_kill() { # $1=片段流
	local segs="$1" seg tok idx
	local -a toks toks2 args
	while IFS= read -r seg; do
		[[ -z "$seg" ]] && continue
		toks=()
		while IFS= read -r tok; do toks+=("$tok"); done < <(printf '%s\n' "$seg" | _selfkill_tokens)
		((${#toks[@]})) || continue
		toks2=()
		while IFS= read -r tok; do toks2+=("$tok"); done < <(_selfkill_expand "${toks[@]}")
		((${#toks2[@]})) || continue
		idx="$(_selfkill_cmd_index "${toks2[@]}")" || continue
		args=("${toks2[@]:idx+1}")
		case "${toks2[$idx]##*/}" in
		pkill)
			if _selfkill_pkill "$CMD" "${args[@]}"; then return 0; fi
			;;
		killall)
			if _selfkill_killall "${args[@]}"; then return 0; fi
			;;
		kill)
			if _selfkill_kill "${args[@]}"; then return 0; fi
			;;
		esac
	done <<<"$segs"
	return 1
}

# 冻结匹配：主规则=片段行首词序列命中（命令位置限定）；首词 basename
# 归一化堵完整路径绕过；再执行通道首词退回段内子串匹配堵引号包裹的
# 间接执行；参数级规则（frozen_command_args）按归一化首词命中后再对整段
# 跑 ERE，并支持 unless 反向豁免——「命令本身无害、危险在参数里」的
# rm/pip 一类靠它表达（逐项不变量见 gate-core.md）。输出命中的冻结项，
# 无命中输出空；参数级命中输出 `ARGS:<命令>`。
_match_frozen_in_segments() { # $1=片段流 $2=frozen 列表 $3=参数级规则(换行分隔)
	printf '%s\n' "$1" | awk -v frozen="$2" -v argrules="${3:-}" '
    # 引号内容抹成空格：词序列主模式看 bare（引号内文本不参与命令位置
    # 判定），再执行通道的段内子串看 norm（`sh -c "sudo x"` 仍命中）。
    function strip_quoted(s,   i, c, q, out, n) {
      out = ""; q = ""; n = length(s)
      for (i = 1; i <= n; i++) {
        c = substr(s, i, 1)
        if (q != "") { if (c == q) q = ""; out = out " "; continue }
        if (c == "\047" || c == "\"") { q = c; out = out " "; continue }
        out = out c
      }
      return out
    }
    BEGIN {
      n = split(frozen, arr, "\n")
      for (i = 1; i <= n; i++) {
        f = arr[i]
        if (f == "") continue
        orig[++m] = f
        # 主模式：词序列、词间允许插入完整词；兜底模式：词边界子串
        nw = split(f, fw, " ")
        for (w = 1; w <= nw; w++) gsub(/[\\^$.|+()\[\]{}*?]/, "\\\\&", fw[w])
        pats[m] = "^" fw[1]
        subpat[m] = "(^|[^A-Za-z0-9_-])" fw[1]
        for (w = 2; w <= nw; w++) {
          gap = "([[:space:]]+[^[:space:]]+)*[[:space:]]+"
          pats[m] = pats[m] gap fw[w]
          subpat[m] = subpat[m] gap fw[w]
        }
        pats[m] = pats[m] "([[:space:]]|$)"
        subpat[m] = subpat[m] "([^A-Za-z0-9_-]|$)"
      }
      # 参数级规则：<首词>\t<ERE>\t<unless-ERE>
      na = split(argrules, aline, "\n")
      for (i = 1; i <= na; i++) {
        if (aline[i] == "") continue
        nf = split(aline[i], af, "\t")
        if (nf < 2 || af[1] == "") continue
        acmd[++ma] = af[1]
        areg[ma] = af[2]
        aunl[ma] = (nf >= 3) ? af[3] : ""
      }
    }
    {
      raw = $0
      norm = $0
      # 循环剥 env 赋值前缀（FOO=/x sudo … → sudo …）
      while (match(norm, /^[A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+/))
        sub(/^[A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+/, "", norm)
      w = norm; sub(/[[:space:]].*/, "", w)
      if (index(w, "/") > 0) {
        sub(/.*\//, "", w)
        rest = norm; sub(/^[^[:space:]]*/, "", rest)
        norm = w rest
      }
      channel = (norm ~ /^(sh|bash|dash|ash|env|nohup|xargs|ssh|parallel|find|exec)([[:space:]]|$)/) ? 1 : 0
      bare = strip_quoted(norm)
      for (j = 1; j <= m; j++) {
        if (bare ~ pats[j]) { print orig[j]; exit }
        if (channel && norm ~ subpat[j]) { print orig[j]; exit }
      }
      # 参数级：unless 对原始片段（含完整路径）判定，支持 venv 路径豁免；
      # key 允许版本后缀（python3 覆盖 python3.11）
      for (k = 1; k <= ma; k++) {
        if (w != acmd[k] && w !~ ("^" acmd[k] "[0-9][0-9.]*$")) continue
        if (aunl[k] != "" && raw ~ aunl[k]) continue
        if (norm ~ areg[k]) { print "ARGS:" acmd[k]; exit }
      }
      # 参数级穿单层包装（gate-core.md 不变量 22）：首词是 shell / 包装器
      # 时，把片段去引号重新切词，从真正的命令词起重组成子命令，再跑同一
      # 条 ERE——shell -c 载荷里的 rm -rf /、timeout 包装的 rm -rf ~、
      # xargs rm -rf / 都因此命中。find 只在会执行命令的谓词下重组成立，
      # 避免 find -name 的纯文本参数被误判。
      if (w ~ /^(sh|bash|zsh|dash|ash|fish|env|nohup|xargs|ssh|parallel|find|exec|timeout|nice|stdbuf|command|builtin)$/ &&
          !(w == "find" && norm !~ /[[:space:]](-exec|-execdir|-delete)([[:space:]]|$)/)) {
        flat = norm
        gsub(/["\047]/, "", flat)
        ntok = split(flat, tk, /[[:space:]]+/)
        for (q = 1; q <= ntok; q++) {
          ww = tk[q]; sub(/.*\//, "", ww)
          for (k = 1; k <= ma; k++) {
            if (ww != acmd[k] && ww !~ ("^" acmd[k] "[0-9][0-9.]*$")) continue
            sub_cmd = ""
            for (r = q; r <= ntok; r++) sub_cmd = sub_cmd (r > q ? " " : "") tk[r]
            if (aunl[k] != "" && sub_cmd ~ aunl[k]) continue
            if (sub_cmd ~ areg[k]) { print "ARGS:" acmd[k]; exit }
          }
        }
      }
    }
  '
}

# resolve_path <path> <logical|physical>：logical 不解析 symlink，
# physical 解析——双路径分工见 gate-core.md（edit 检查依赖两者）。
resolve_path() {
	local p="$1" mode="$2"
	# shellcheck disable=SC2088 # 匹配字面 ~/ 前缀
	case "$p" in
	"~") p="$HOME" ;;
	"~/"*) p="${HOME}${p:1}" ;;
	esac
	if command -v realpath >/dev/null 2>&1; then
		if [[ "$mode" == "physical" ]]; then
			realpath -mP "$p" 2>/dev/null || realpath -ms "$p" 2>/dev/null || printf '%s' "$p"
		else
			realpath -ms "$p" 2>/dev/null || printf '%s' "$p"
		fi
	else
		readlink -f "$p" 2>/dev/null || printf '%s' "$p"
	fi
}

# cwd_under <dir>：GATE_CWD 是否位于 dir 子树内；物理解析防软链误判。
cwd_under() {
	local base cwd
	# shellcheck disable=SC2088 # 匹配字面 ~/ 前缀
	case "$1" in
	"~") base="$HOME" ;;
	"~/"*) base="${HOME}${1:1}" ;;
	*) base="$1" ;;
	esac
	base="$(resolve_path "$base" physical)"
	cwd="$(resolve_path "${GATE_CWD:-$PWD}" physical)"
	[[ -n "$base" && ("$cwd" == "$base" || "$cwd" == "$base/"*) ]]
}

PREFIX='(^|[;&|()$]|&&|\|\|)[[:space:]]*'

# ─── bash 命令判定 ───────────────────────────────────────────────────────────
#
# 阶段约定：命中并 emit → return 0（主流程终止）；未命中 → return 1。
# 顺序与早退语义不可变（gate-core.md §判定流水线）。

# 1a 冻结命令 + guix system 宽匹配。预演豁免是片段级的：仅剔除
# 「blue + --dry-run」「just + 非空 dry=」「guix-center + --dry-run」
# 「apply.scm + --print」片段（gate-core.md）。
check_frozen_commands() { # $1=片段流
	local raw_segments="$1" frozen_list args_list segments hit
	# 灾难级规则前置：先于数据层匹配，因此数据层只能加严、无法放宽
	frozen_list="$(printf '%s\n%s' "$GATE_CATASTROPHIC_FROZEN" "$(jq -r '.frozen_commands[]?' <<<"$MERGED" 2>/dev/null)")"
	args_list="$(printf '%s\n%s' "$GATE_CATASTROPHIC_ARGS" "$(jq -r '.frozen_command_args? // {} | to_entries[]
		| "\(.key)\t\(.value.pattern)\t\(.value.unless // "")"' <<<"$MERGED" 2>/dev/null)")"
	segments="$(printf '%s\n' "$raw_segments" |
		awk '{ split($0, w, " "); c = w[1]; sub(/.*\//, "", c)
		       # 预演豁免：只看不动的形态不触发冻结
		       if ((c == "blue" && ($0 ~ /--dry-run/ || $0 ~ /^[^[:space:]]*blue[[:space:]]+help([[:space:]]|$)/)) ||
		           (c == "just" && $0 ~ /(^|[[:space:]])dry=[^[:space:]]/) ||
		           (c == "guix" && $0 ~ /--dry-run([[:space:]]|$)/) ||
		           (c == "guix-center" && $0 ~ /--dry-run([[:space:]]|$)/) ||
		           (c == "apply.scm" && $0 ~ /(^|[[:space:]])--print([[:space:]]|$)/)) next
		       # git clean 的 dry-run（-n / --dry-run）不删任何东西
		       if (c == "git" && $0 ~ /[[:space:]]clean[[:space:]]/ &&
		           ($0 ~ /(^|[[:space:]])--dry-run([[:space:]]|$)/ ||
		            $0 ~ /(^|[[:space:]])-[a-zA-Z]*n[a-zA-Z]*([[:space:]]|$)/)) next
		       # git restore 只动索引（--staged / -S）且未同时改工作区时无破坏面
		       if (c == "git" && $0 ~ /[[:space:]]restore[[:space:]]/ &&
		           $0 ~ /(^|[[:space:]])(--staged|-S)[[:space:]]/ &&
		           $0 !~ /(^|[[:space:]])(--worktree|-W)([[:space:]]|$)/ &&
		           $0 !~ /(^|[[:space:]])-[a-zA-Z]*W/) next
		       print }')"
	if [[ -n "$segments" ]] &&
		{ [[ -n "${frozen_list//$'\n']/}" ]] || [[ -n "${args_list//$'\n']/}" ]]; }; then
		hit="$(_match_frozen_in_segments "$segments" "$frozen_list" "$args_list")"
		if [[ -n "$hit" ]]; then
			local name="${hit#ARGS:}" ALT=""
			ALT="$(jq -r --arg k "$name" '.redirect_conventions[$k] // empty' <<<"$MERGED" 2>/dev/null)"
			if [[ "$name" == "rm" ]]; then
				emit BLOCK "rm 递归删除已冻结：目标是根、家目录本身、系统目录、.git 元数据或通配。家目录下的具体子目录（~/build、~/.cache/x）、临时目录与仓库内构建产物不受限，照常 rm -rf。"
			elif [[ -n "$ALT" && "$NO_WRITE_TOOLS" != "1" ]]; then
				emit BLOCK "${ALT}"
			elif [[ "$hit" == ARGS:* ]]; then
				local REASON
				REASON="$(jq -r --arg k "$name" '.frozen_command_args[$k].reason // empty' <<<"$MERGED" 2>/dev/null)"
				case "$name" in
				dd) REASON='dd 直接写设备或系统路径已冻结（写坏分区表或引导不可逆）。写普通文件请改用重定向。' ;;
				esac
				emit BLOCK "${REASON:-冻结命令「${name}」的危险参数形态禁止由 agent 执行（会污染声明式状态或不可逆）。如确需执行请提醒用户手动运行。}"
			else
				emit BLOCK "冻结命令「${name}」禁止由 agent 执行。如确需执行请提醒用户手动运行。"
			fi
			return 0
		fi
	fi
	# guix system 宽匹配改为片段级：需同时存在「首词为 guix 的片段」与
	# 「首词为 system 且第二词 reconfigure/init 的片段」。堵住 time-machine
	# 的 `--` 包装，同时放过 echo/grep 一类文本命中（gate-core.md 不变量 5）。
	if printf '%s\n' "$segments" | awk '
		{ split($0, w, " "); c = w[1]; sub(/.*\//, "", c)
		  if (c == "guix" && $0 ~ /(^|[[:space:]])system[[:space:]]+(reconfigure|init)([[:space:]]|$)/) hit = 1 }
		END { exit hit ? 0 : 1 }'; then
		emit BLOCK "禁止 guix system reconfigure/init（含 time-machine 包装，需 sudo）。验证请用 \`just dry=1 rebuild\`；固化请提醒用户手动运行。"
		return 0
	fi
	return 1
}

# 1c 交互式命令——按片段流判定（命令位置），不匹配参数/引号内文本。
# 片段流已做引号感知切分，`grep 'a|less|b'` 与 python 里的 `man = …`
# 都不会再被当成命令（gate-core.md 不变量 9）。
check_interactive_commands() { # $1=片段流
	local segs="$1" name
	while IFS= read -r name; do
		[[ -z "$name" ]] && continue
		if printf '%s\n' "$segs" | awk -v n="$name" '
			{ w = $1; if (w == "") next; sub(/.*\//, "", w); if (w == n) hit = 1 }
			END { exit hit ? 0 : 1 }'; then
			# 无写工具会话不引导「请使用对应工具」——该模式通常没有对应工具可调
			if [[ "$NO_WRITE_TOOLS" == "1" ]]; then
				emit BLOCK "禁止交互式命令 ${name}（无 TTY 会挂起）"
			else
				emit BLOCK "禁止交互式命令 ${name}（无 TTY 会挂起），请使用对应工具"
			fi
			return 0
		fi
	done < <(jq -r '.interactive_commands[]?' <<<"$MERGED" 2>/dev/null)
	# 裸 REPL 仅无参数调用时禁
	while IFS= read -r name; do
		[[ -z "$name" ]] && continue
		if printf '%s\n' "$segs" | awk -v n="$name" '
			{ w = $1; if (w == "") next; sub(/.*\//, "", w); if (w == n && NF == 1) hit = 1 }
			END { exit hit ? 0 : 1 }'; then
			emit BLOCK "禁止裸 REPL ${name}，请使用 ${name} -c '...' 或脚本"
			return 0
		fi
	done < <(jq -r '.bare_repl_commands[]?' <<<"$MERGED" 2>/dev/null)
	return 1
}

# 1d Git 限制——同样按片段流判定，避免 commit message 里的
# `git add -p` 字样把整条提交拦掉。
check_git_rules() { # $1=片段流
	local segs="$1" piped_add=0
	# 管道喂答案的非交互用法（printf 输出接 git add -p）不算交互式
	if printf '%s' "$CMD" | grep -qE '(printf|echo|yes|cat|seq)[^|]*\|[^|]*git[[:space:]]+add([[:space:]]|$)'; then
		piped_add=1
	fi
	if [[ "$piped_add" -eq 0 ]] && printf '%s\n' "$segs" | awk '
		{ w = $1; sub(/.*\//, "", w)
		  if (w == "git" && $0 ~ /[[:space:]]add[[:space:]]/ && $0 ~ /(^|[[:space:]])-[a-z]*p[a-z]*([[:space:]]|$)/) hit = 1 }
		END { exit hit ? 0 : 1 }'; then
		emit BLOCK "禁止 git add -p（交互式）"
		return 0
	fi
	if printf '%s\n' "$segs" | awk '
		{ w = $1; sub(/.*\//, "", w)
		  if (w == "git" && $0 ~ /[[:space:]]rebase[[:space:]]/ && $0 ~ /(^|[[:space:]])-[a-z]*i[a-z]*([[:space:]]|$)/) hit = 1 }
		END { exit hit ? 0 : 1 }'; then
		emit BLOCK "禁止 git rebase -i（交互式）"
		return 0
	fi
	return 1
}

# 1b 下载即执行——网络取来的内容直接交给 shell/解释器：不落地、无版本
# 记录（不可复现），且绕过任何审阅（gate-core.md 不变量 19）。容器前缀
# 已在 0b 旁路，容器内的同类用法不受此约束。
check_dynamic_shell_source() { # $1=片段流
	local dl='^(curl|wget|fetch|aria2c|http|https|xh|xhs|nc|ncat|netcat)$'
	# a/b. 同一行内既有下载器、又有管道交给 shell 或解释器 stdin/-c。
	# 两个条件必须同行——否则 `cmd | python3 -c`（普通管道）会被误拦。
	local kind
	kind="$(printf '%s\n' "$CMD" | awk '
		{ if ($0 !~ /(curl|wget|fetch|aria2c)/) next
		  if ($0 ~ /\|[[:space:]]*(sudo[[:space:]]+)?(sh|bash|zsh|dash|ash|fish)[[:space:]]*([;&|]|$)/) { print "shell"; exit }
		  if ($0 ~ /\|[[:space:]]*(python[0-9.]*|node|ruby|perl|deno|guile)[[:space:]]+-([[:space:]]|$)/) { print "interp"; exit } }')"
	if [[ -n "$kind" ]]; then
		if [[ "$kind" == "interp" ]]; then
			emit BLOCK '禁止把网络内容直接交给解释器执行（curl/wget | python3 -）：内容不落地、不可复现。请先下载到文件、查看后再执行。'
		else
			emit BLOCK '禁止把网络内容直接交给 shell 执行（curl/wget | bash）：内容不落地、不可复现，且绕过审阅。请先下载到文件、查看后再执行；需要工具请走 guix shell。'
		fi
		return 0
	fi
	# c. 命令替换 / 进程替换直接交给 shell：bash -c "$(curl …)"、bash <(curl …)
	if printf '%s' "$CMD" | grep -qE '(sh|bash|zsh|dash|ash|fish)[[:space:]]+(-c[[:space:]]+)?["'"'"']?[<$]\([[:space:]]*(curl|wget|fetch|aria2c|xh|http|https)[[:space:]]'; then
		emit BLOCK '禁止执行网络下载的内容（bash -c "$(curl …)" / bash <(curl …)）：不可复现且绕过审阅。请先下载到文件、查看后再执行。'
		return 0
	fi
	# d. 下载到文件后在同一条命令里立刻执行（bash -n 语法检查放行）
	if printf '%s\n' "$1" | awk -v dl="$dl" '
		{ w = $1; sub(/.*\//, "", w)
		  if (w ~ dl) {
		    if (match($0, /(-o|--output|-O)[[:space:]]+[^[:space:]]+/)) {
		      f = substr($0, RSTART, RLENGTH); sub(/^(-o|--output|-O)[[:space:]]+/, "", f); got = f
		    } else if (match($0, /(^|[^0-9&])>[[:space:]]*[^[:space:]]+/)) {
		      f = substr($0, RSTART, RLENGTH); sub(/.*>[[:space:]]*/, "", f); got = f
		    }
		    next
		  }
		  if (got != "" && index($0, got) > 0 &&
		      (w ~ /^(sh|bash|zsh|dash|ash|fish)$/ ||
		       (w ~ /^(python[0-9.]*|node|ruby|perl)$/ && $0 !~ /(^|[[:space:]])-[a-zA-Z]*[ce]([[:space:]]|$)/)) &&
		      $0 !~ /(^|[[:space:]])-[a-zA-Z]*n[a-zA-Z]*([[:space:]]|$)/) hit = 1 }
		END { exit hit ? 0 : 1 }'; then
		emit BLOCK '禁止把刚下载的文件立即执行（curl -o x.sh && bash x.sh）：执行前应先查看内容。请下载后单独检查，再执行。'
		return 0
	fi
	return 1
}

# 1e 块设备写入——重定向写裸设备直接毁分区表/文件系统，没有回退路径
# （gate-core.md 不变量 20）。
check_block_device_write() {
	if printf '%s' "$CMD" | grep -qE '(^|[^0-9&])>>?[[:space:]]*/dev/(sd[a-z]|hd[a-z]|vd[a-z]|nvme[0-9]|mmcblk[0-9]|md[0-9]|dm-[0-9]|mapper/|disk/)'; then
		emit BLOCK '禁止直接写入块设备（> /dev/sdX 一类）：会破坏分区表或文件系统且不可恢复。确有需要请提醒用户在终端手动执行。'
		return 0
	fi
	return 1
}

# 3 规则源保护——anchors.json / gate 内核是护栏本体。edit 工具侧由
# check_meta_frozen 与 frozen_paths 拦，bash 侧若不管，一句 sed -i 就
# 把闸拆了（gate-core.md 不变量 21）。按片段判：整条命令只要有一个写
# 片段碰到规则源就拦，读片段（cat/grep/jq/git diff 一类）不受限。
check_protected_rule_files() { # $1=片段流
	if printf '%s\n' "$1" | awk '
		{ w = $1; if (w == "") next
		  sub(/.*\//, "", w)
		  if ($0 !~ /anchors[.]json|anchors-lib[.]sh|gate-core[.]sh/) next
		  # 重定向的目标就是规则源时无条件算写（连只读命令也不例外）
		  if ($0 ~ /(^|[^0-9&])>>?[[:space:]]*[^[:space:]]*(anchors[.]json|anchors-lib[.]sh|gate-core[.]sh)/) { hit = 1; next }
		  # 纯变量赋值行（G=~/.agents/gate-core.sh）不是写操作
		  if ($1 ~ /^[A-Za-z_][A-Za-z0-9_]*=/) next
		  # 调用 gate 自身做判定（<gate-core.sh> bash|edit …）不是改它
		  if ($0 ~ /gate-core[.]sh[[:space:]]+(bash|edit)([[:space:]]|$)/) next
		  # 解释器内联代码：只有出现写意图才算改，纯读取放行
		  if (w ~ /^(python[0-9.]*|node|ruby|perl|guile|deno)$/) {
		    if ($0 ~ /write|rmtree|unlink|remove|rename|truncate|(open[[:space:]]*\([^)]*,[[:space:]]*["\047][wax]["\047])/) hit = 1
		    next
		  }
		  # sed 的 -n 只读打印，只有 -i 才写
		  if (w == "sed" && $0 ~ /(^|[[:space:]])-[a-zA-Z]*n[a-zA-Z]*([[:space:]]|$)/ &&
		      $0 !~ /(^|[[:space:]])-[a-zA-Z]*i[a-zA-Z]*([[:space:]]|$)/) next
		  if (w ~ /^(cat|head|tail|less|more|bat|grep|rg|jq|yq|wc|diff|stat|ls|file|test|shellcheck|readlink|realpath|pwd|echo|which|type)$/) next
		  if (w ~ /^(sh|bash|zsh|dash|ash|fish)$/ &&
		      $0 ~ /(^|[[:space:]])-[a-zA-Z]*n[a-zA-Z]*([[:space:]]|$)/ &&
		      $0 !~ /(^|[[:space:]])-[a-zA-Z]*c[a-zA-Z]*([[:space:]]|$)/) next
		  if (w == "shfmt" && $0 !~ /(^|[[:space:]])-[a-zA-Z]*w[a-zA-Z]*([[:space:]]|$)/) next
		  if ((w == "echo" || w == "printf") && $0 !~ /(^|[^0-9&])>>?/) next
		  # git 走正向白名单：取子命令后判断，未列出的按写操作处理
		  if (w == "git") {
		    gc = ""; gs = 0
		    for (i = 2; i <= NF; i++) {
		      if (gs) { gs = 0; continue }
		      if ($i == "-C" || $i == "-c" || $i == "--git-dir" || $i == "--work-tree" || $i == "--namespace" || $i == "--exec-path" || $i == "--config-env") { gs = 1; continue }
		      if ($i ~ /^-/) continue
		      gc = $i; break
		    }
		    if (gc ~ /^(status|diff|log|show|blame|shortlog|describe|rev-parse|rev-list|ls-files|ls-tree|cat-file|name-rev|merge-base|count-objects|grep|reflog|whatchanged|version|help)$/) next
		  }
		  hit = 1 }
		END { exit hit ? 0 : 1 }'; then
		emit BLOCK '禁止 agent 修改 gate 规则源（anchors.json / anchors-lib.sh / gate-core.sh）：护栏不能自己批准自己。调整规则请提醒用户人工编辑源文件后 blue home。'
		return 0
	fi
	return 1
}

# 取命令行里的子命令：跳过程序名、无参选项，以及会吃掉参数的全局选项。
# 解析不出时返回 1（调用方按「非只读」处理）。
_cmd_subcommand() {
	local -a words
	read -r -a words <<< "$1"
	local i=1 skip=0 w
	while (( i < ${#words[@]} )); do
		w="${words[$i]}"
		if (( skip )); then skip=0; ((i++)); continue; fi
		case "$w" in
		-C | -c | --git-dir | --work-tree | --namespace | --exec-path | --config-env | -L | --channels | --profile | --manifest | -e | --expression | -f | --file)
			skip=1
			;;
		-*) ;;
		*)
			printf '%s' "$w"
			return 0
			;;
		esac
		((i++))
	done
	return 1
}

# git 只读子命令（正向白名单）。未列出的一律按写操作处理：将来新增的
# git 子命令默认拿不到 AUTO_ALLOW，不会再因为黑名单漏一个名字就放行。
_git_readonly_subcommand() {
	case "$1" in
	status | diff | log | show | blame | shortlog | describe | rev-parse | \
		rev-list | ls-files | ls-tree | cat-file | name-rev | merge-base | \
		count-objects | grep | reflog | whatchanged | version | help)
		return 0
		;;
	esac
	return 1
}

# 2 只读白名单——必须位于全部硬拦截之后（不构成绕过）；仅对无连接符、
# 无输出重定向的单条命令发 AUTO_ALLOW，搭车形态回落默认确认流。
# 重定向门控排除 `2>`/`&>` 一类纯 stderr/fd 重定向，只拦真正的写文件重定向
# （`echo x > /etc/hosts` 不再拿到 AUTO_ALLOW，见 gate-core.md 不变量 8）。
check_readonly_whitelist() {
	if printf '%s' "$CMD" | grep -qE '[;&|`]|\$\(|(^|[^0-9&])>'; then :; else
		case "$BASE" in
		cat | head | tail | bat | echo | printf | seq | date | uptime)
			emit AUTO_ALLOW ""
			return 0
			;;
		wc | sort | uniq | tr | cut | column | rev | tac | paste | comm | diff)
			emit AUTO_ALLOW ""
			return 0
			;;
		whoami | id | hostname | uname | pwd | printenv | which | whereis | command | type)
			emit AUTO_ALLOW ""
			return 0
			;;
		env)
			# env 后跟命令就是执行包装器（`env rm -rf /`），只有「全为
			# NAME=VALUE 赋值或选项」才是只读查看（gate-core.md 不变量 8）
			if printf '%s' "$CMD" | awk '{ for (i = 2; i <= NF; i++) if ($i !~ /^[A-Za-z_][A-Za-z0-9_]*=/ && $i !~ /^-/) exit 1 }'; then
				emit AUTO_ALLOW ""
				return 0
			fi
			;;
		file | stat | realpath | readlink | basename | dirname | test | true | false)
			emit AUTO_ALLOW ""
			return 0
			;;
		ls | tree | dust | df | free)
			emit AUTO_ALLOW ""
			return 0
			;;
		rg | ag | ack | fd)
			emit AUTO_ALLOW ""
			return 0
			;;
		jq | yq | mlr)
			emit AUTO_ALLOW ""
			return 0
			;;
		dig | nslookup | host | ping | traceroute)
			emit AUTO_ALLOW ""
			return 0
			;;
		guix)
			local sub
			if sub="$(_cmd_subcommand "$CMD")"; then
				case "$sub" in
				describe | show | search | hash | lint | size | graph | weather)
					emit AUTO_ALLOW ""
					return 0
					;;
				esac
			fi
			;;
		git)
			# 正向白名单：只放行明确的只读子命令，其余回落确认流。
			local sub
			if sub="$(_cmd_subcommand "$CMD")" && _git_readonly_subcommand "$sub"; then
				emit AUTO_ALLOW ""
				return 0
			fi
			;;
		esac
	fi
	return 1
}

# 4 命令改写 + 5 非阻塞提示（无拦截语义，恒 return 0）
apply_rewrites_and_hints() {
	local REWRITTEN="$CMD" NOTES=""
	local builtin_rw has_npm has_pip
	builtin_rw="$(jq -r '.builtin_rewrite' <<<"$MERGED" 2>/dev/null || printf 'true')"
	if [[ "$builtin_rw" == "true" ]]; then
		has_npm="$(jq -r '.rewrite | has("npm")' <<<"$MERGED" 2>/dev/null || printf 'false')"
		has_pip="$(jq -r '.rewrite | has("pip") or has("pip3")' <<<"$MERGED" 2>/dev/null || printf 'false')"
		if [[ "$has_npm" != "true" ]] && printf '%s' "$CMD" | grep -qE '(^|[|&;])[[:space:]]*npm\b'; then
			REWRITTEN="$(printf '%s' "$REWRITTEN" | sed -E 's/(^|[|&;])[[:space:]]*npm\b/\1pnpm/g')"
			NOTES="${NOTES:+$NOTES; }npm → pnpm"
		fi
		if [[ "$has_pip" != "true" ]] && printf '%s' "$CMD" | grep -qE '(^|[|&;])[[:space:]]*pip3?\b'; then
			REWRITTEN="$(printf '%s' "$REWRITTEN" | sed -E 's/(^|[|&;])[[:space:]]*pip3?\b/\1uv pip/g')"
			NOTES="${NOTES:+$NOTES; }pip → uv pip"
		fi
	fi
	local from to new
	while IFS=$'\t' read -r from to; do
		[[ -z "$from" ]] && continue
		esc_from="$(sed_escape_re "$from")"
		esc_to="$(sed_escape_repl "$to")"
		new="$(printf '%s' "$REWRITTEN" | sed -E "s#(^|[|&;])[[:space:]]*${esc_from}\\b#\\1${esc_to}#g")"
		if [[ "$new" != "$REWRITTEN" ]]; then
			REWRITTEN="$new"
			NOTES="${NOTES:+$NOTES; }${from} → ${to}"
		fi
	done < <(jq -r '.rewrite | to_entries[] | "\(.key)\t\(.value)"' <<<"$MERGED" 2>/dev/null)
	[[ "$REWRITTEN" != "$CMD" ]] && emit REWRITTEN "$REWRITTEN"

	# 无写工具会话整条抑制（gate-core.md）
	[[ -n "$NOTES" && "$NO_WRITE_TOOLS" != "1" ]] && emit NOTES "本机偏好命令替代：${NOTES}；如适用请改用后重新执行"
	local pat msg REDIRECT_PAT="" REDIRECT_MSG=""
	while IFS=$'\t' read -r pat msg; do
		[[ -z "$pat" ]] && continue
		if [[ "$CMD" == *"$pat"* ]] && [[ ${#pat} -gt ${#REDIRECT_PAT} ]]; then
			REDIRECT_PAT="$pat"
			REDIRECT_MSG="${msg}"
		fi
	done < <(jq -r '.redirect_conventions | to_entries[] | "\(.key)\t\(.value)"' <<<"$MERGED" 2>/dev/null)
	[[ -n "$REDIRECT_MSG" && "$NO_WRITE_TOOLS" != "1" ]] && emit REDIRECT "$REDIRECT_MSG"

	# 项目内环境（uv / .venv）放行，只做一条防抖的长期归宿提示：
	# 用户明确「项目内用 uv 可以，安装到系统不行」，故不拦只提示，
	# 且 30 分钟内只提示一次（gate-core.md 不变量 17）。
	if [[ "$NO_WRITE_TOOLS" != "1" ]] &&
		printf '%s' "$CMD" | grep -qE '(^|[|&;[:space:]])(uv[[:space:]]|\.venv/|/venv/bin/|\.tox/)'; then
		emit_throttled guix-shell "项目内自建环境（uv/venv）允许；本机长期归宿是 guix shell（声明式、可复现）。系统级包请改 source/config.org 后 blue rebuild。" 1800
	fi
	return 0
}

gate_bash() {
	local CMD="$1"
	# 0 人工总开关（最优先）：存在即静默放行，不输出任何内容
	# （暂停态对 agent 不可见，与护栏不存在时表现一致）
	if [[ -f "$GATE_PAUSE_FILE" ]]; then
		return 0
	fi
	local FIRST BASE SEGMENTS
	FIRST="$(trim "$CMD")"
	FIRST="${FIRST%%[[:space:]]*}"
	BASE="$(basename "${FIRST:-cmd}" 2>/dev/null || printf '%s' "${FIRST:-cmd}")"

	# 0b 容器前缀旁路：容器内状态本就不在声明式管辖范围（容器里也没有
	# 部署 gate），整条命令放行。宿主侧的文件写入仍由 edit 判定与
	# frozen_paths 兜底（gate-core.md 不变量 16）。
	case "$BASE" in
	podman | docker | distrobox | toolbox | nixos-container | systemd-nspawn)
		return 0
		;;
	esac

	# 片段流只算一次，三个命令位置检查共用（gate-core.md 不变量 1/9）
	SEGMENTS="$(printf '%s\n' "$CMD" | _cmd_segments)"

	if check_frozen_commands "$SEGMENTS"; then return 0; fi
	if check_self_kill "$SEGMENTS"; then return 0; fi
	if check_dynamic_shell_source "$SEGMENTS"; then return 0; fi
	if check_interactive_commands "$SEGMENTS"; then return 0; fi
	if check_git_rules "$SEGMENTS"; then return 0; fi
	if check_block_device_write; then return 0; fi
	if check_readonly_whitelist; then return 0; fi
	if check_protected_rule_files "$SEGMENTS"; then return 0; fi
	apply_rewrites_and_hints
	return 0
}

# ─── 文件写入判定 ─────────────────────────────────────────────────────────────

# 与 gate_bash 同一阶段约定。

# 1a meta-frozen——逻辑路径比对（物理解析到 /gnu/store 会让等值判断失效）。
# _meta_frozen 支持 {"unless_inside": "<dir>"} 条件豁免（gate-core.md）。
check_meta_frozen() {
	if [[ "$BASENAME" == "anchors.json" ]]; then
		local GA_RESOLVED
		GA_RESOLVED="$(resolve_path "$HOME/.agents/anchors.json" logical)"
		if [[ "$LOGICAL" == "$GA_RESOLVED" ]]; then
			emit BLOCK "全局 anchors.json 是冻结规则源（meta-frozen），禁止 agent 修改。如需调整全局冻结规则请人工编辑。"
			return 0
		fi
		if [[ -f "$LOGICAL" ]]; then
			local MF_KIND MF_SCOPE
			MF_KIND="$(jq -r '._meta_frozen | type' "$LOGICAL" 2>/dev/null || printf 'null')"
			if [[ "$MF_KIND" == "boolean" ]] && jq -e '._meta_frozen == true' "$LOGICAL" >/dev/null 2>&1; then
				emit BLOCK "该 anchors.json 声明了 _meta_frozen，禁止 agent 修改（人工锁定的项目 gate）。如需调整请人工编辑。"
				return 0
			fi
			if [[ "$MF_KIND" == "object" ]]; then
				MF_SCOPE="$(jq -r '._meta_frozen.unless_inside // empty' "$LOGICAL" 2>/dev/null)"
				if [[ -n "$MF_SCOPE" ]] && ! cwd_under "$MF_SCOPE"; then
					emit BLOCK "该 anchors.json 声明了 _meta_frozen（cwd 不在 ${MF_SCOPE} 内），禁止 agent 修改。如需调整请人工编辑。"
					return 0
				fi
			fi
		fi
	fi
	return 1
}

# 1b frozen_paths：逻辑/物理双查——物理路径防「软链中转写入」；
# 对象形式 {"path","unless_inside"} 逐条目条件豁免（gate-core.md）。
check_frozen_paths() {
	local frozen unless exp entry
	while IFS= read -r entry; do
		[[ -z "$entry" ]] && continue
		frozen="$(jq -r 'if type == "string" then . else (.path // empty) end' <<<"$entry" 2>/dev/null)"
		[[ -z "$frozen" ]] && continue
		unless="$(jq -r 'if type == "object" then (.unless_inside // empty) else empty end' <<<"$entry" 2>/dev/null)"
		if [[ -n "$unless" ]] && cwd_under "$unless"; then
			continue
		fi
		# shellcheck disable=SC2088 # 匹配字面 ~/ 前缀条目
		case "$frozen" in
		"~/"*)
			exp="${HOME}${frozen:1}"
			# 尾斜杠必须剥掉，否则 "$exp/"* 双斜杠模式永不匹配
			exp="${exp%/}"
			if [[ "$LOGICAL" == "$exp" || "$LOGICAL" == "$exp/"* ]] || [[ "$PHYSICAL" == "$exp" || "$PHYSICAL" == "$exp/"* ]]; then
				emit BLOCK "冻结路径「${frozen}」禁止 agent 写入（gate/安全规则源）。确需修改请人工编辑源文件后 blue home 生效。"
				return 0
			fi
			;;
		*)
			if [[ $INSIDE -eq 1 && "$REL" == "$frozen"* ]] || [[ $INSP -eq 1 && "$RELP" == "$frozen"* ]] ||
				[[ "$LOGICAL" == *"$frozen" ]] || [[ "$PHYSICAL" == *"$frozen" ]]; then
				emit BLOCK "冻结路径「${frozen}」禁止 agent 写入（构建产物/锁文件/gate 规则源）。确需修改请人工编辑源文件。"
				return 0
			fi
			;;
		esac
	done < <(jq -c '.frozen_paths[]?' <<<"$MERGED" 2>/dev/null)
	return 1
}

# 1c frozen_globs：含 / 的对 RELP 匹配，不含 / 的对 basename 匹配
check_frozen_globs() {
	if [[ $INSP -eq 1 ]]; then
		local glob ere
		while IFS= read -r glob; do
			[[ -z "$glob" ]] && continue
			ere="$(glob_to_ere "$glob")"
			if [[ "$glob" == */* ]]; then
				if printf '%s\n' "$RELP" | grep -qE "$ere"; then
					emit BLOCK "冻结 glob「${glob}」禁止写入（项目级 gate）。"
					return 0
				fi
			elif printf '%s' "$BASENAME" | grep -qE "$ere"; then
				emit BLOCK "冻结 glob「${glob}」禁止写入（项目级 gate）。"
				return 0
			fi
		done < <(jq -r '.frozen_globs[]?' <<<"$MERGED" 2>/dev/null)
	fi
	return 1
}

# 1d 部署位置保护——只拦真正由 dotfiles 部署的只读副本：逻辑路径位于
# ~/.config/~/.local/~/.agents 下，且物理解析后落在 /gnu/store 里（immutable
# 包复制进 store 的副本，形如 <hash>-home-<包>--<文件>）。尚未部署、或不归
# dotfiles 管理的普通文件放行；项目内（INSIDE=1）豁免。store 软链是部署设计，
# 不是攻击面。
check_deployed_locations() {
	if [[ "$LOGICAL" == "$HOME/.config/"* || "$LOGICAL" == "$HOME/.local/"* || "$LOGICAL" == "$HOME/.agents/"* ]] && [[ $INSIDE -eq 0 ]]; then
		if [[ "$PHYSICAL" == /gnu/store/* ]]; then
			emit BLOCK "禁止直接修改由 dotfiles 部署的只读副本（~/.config/ 或 ~/.local/ 或 ~/.agents/ 下的 store 生成）。请修改 dotfiles/ 源文件后运行 blue home。"
			return 0
		fi
	fi
	return 1
}

# 2 敏感信息检测（stdin 待检内容）+ 3 path_hints；本阶段恒 return 0。
check_sensitive_and_hints() {
	local INPUT
	INPUT="$(cat 2>/dev/null || true)"
	if [[ -n "$INPUT" ]]; then
		local TMPFILE FOUND="" pattern label flags gflag
		TMPFILE="$(mktemp 2>/dev/null || printf '%s/gate-core.%s' "${TMPDIR:-/tmp}" "$$")"
		printf '%s' "$INPUT" >"$TMPFILE"
		while IFS=$'\t' read -r pattern label flags; do
			[[ -z "$pattern" ]] && continue
			gflag="-qE"
			[[ "$flags" == *"i"* ]] && gflag="-qiE"
			if grep $gflag -e "$pattern" "$TMPFILE" 2>/dev/null; then
				FOUND="${FOUND:+$FOUND; }$label"
			fi
		done < <(jq -r '.sensitive_patterns[]? | [.pattern, .label, (.flags // "")] | @tsv' <<<"$MERGED" 2>/dev/null)
		rm -f "$TMPFILE"
		if [[ -n "$FOUND" ]]; then
			emit SENSITIVE "检测到敏感信息: $FOUND。如确认无风险请手动操作。"
			return 0
		fi
	fi

	if [[ $INSIDE -eq 1 ]]; then
		local prefix msg p
		while IFS=$'\t' read -r prefix msg; do
			[[ -z "$prefix" ]] && continue
			p="${prefix%/}/"
			if [[ "$REL" == "$prefix" || "$REL" == "$p"* || "$REL" == "$prefix"* ]]; then
				emit HINT "$msg"
			fi
		done < <(jq -r '.path_hints | to_entries[] | "\(.key)\t\(.value)"' <<<"$MERGED" 2>/dev/null)
	fi
	return 0
}

gate_edit() {
	local FILE="$1"
	# 0 人工总开关：存在即静默放行（同 gate_bash）
	if [[ -f "$GATE_PAUSE_FILE" ]]; then
		return 0
	fi
	local LOGICAL PHYSICAL BASENAME PROJ REL RELP INSIDE=0 INSP=0
	LOGICAL="$(resolve_path "$FILE" logical)"
	PHYSICAL="$(resolve_path "$FILE" physical)"
	BASENAME="${LOGICAL##*/}"
	PROJ="$(find_git_root "${GATE_CWD:-$PWD}")"
	REL="${LOGICAL#"$PROJ"/}"
	RELP="${PHYSICAL#"$PROJ"/}"
	{ [[ "$LOGICAL" == "$PROJ" || "$LOGICAL" == "$PROJ/"* ]] && INSIDE=1; } || true
	{ [[ "$PHYSICAL" == "$PROJ" || "$PHYSICAL" == "$PROJ/"* ]] && INSP=1; } || true

	if check_meta_frozen; then return 0; fi
	if check_frozen_paths; then return 0; fi
	if check_frozen_globs; then return 0; fi
	if check_deployed_locations; then return 0; fi
	check_sensitive_and_hints
	return 0
}

# ─── 入口 ─────────────────────────────────────────────────────────────────────

case "${1:-}" in
bash)
	shift
	gate_bash "$*"
	;;
edit)
	shift
	gate_edit "${1:-}"
	;;
*)
	printf 'usage: gate-core.sh bash <cmd> | edit <file>\n' >&2
	exit 64
	;;
esac
