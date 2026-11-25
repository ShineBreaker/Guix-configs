#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
#
# SPDX-License-Identifier: MIT

# bash-gate.sh — zcode PreToolUse hook for Bash（协议适配器；判定语义在
# ~/.agents/gate-core.sh，本脚本只做协议转换）。
#   stdin  - {"tool_name","tool_input":{"command"},"cwd"}
#   stdout - {"decision":"allow"} | {"additionalContext":"..."} | 空
#   exit   - 0 放行；2 + stderr = block
#   zcode 不支持 updated_input → REWRITTEN 降级为提示（见
#   docs/scripts/agents/zcode-hooks.md）。

set -uo pipefail

CORE="$HOME/.agents/gate-core.sh"
# 人工总开关固定路径（须在核缺失保底之前检查——gate-core.md）
GATE_PAUSE_FILE="/run/agent-gate.off"

deny() {
  printf '%s\n' "$1" >&2
  exit 2
}

# ─── Phase 0: 读 stdin，fail-closed 解析 ─────────────────────────────────────
# python3 缺失 → fail-closed（不静默放行）
command -v python3 >/dev/null 2>&1 || deny "bash-gate：python3 不可用，无法解析输入（fail-closed 拦截）。"
INPUT="$(cat 2>/dev/null || true)"

eval "$(printf '%s' "$INPUT" | python3 -c "
import sys, json, shlex
try:
    d = json.load(sys.stdin)
except Exception:
    print('PARSE_FAIL=1')
    raise SystemExit
ti = d.get('tool_input') or {}
cmd = ti.get('command', '')
if not isinstance(cmd, str):
    cmd = ''
print('CMD=' + shlex.quote(cmd))
print('CWD=' + shlex.quote(d.get('cwd') or ''))
" 2>/dev/null || true)"

# JSON 非空但解析失败 → fail-closed（fail-open 是已知绕过面）
if [[ "${PARSE_FAIL:-}" == "1" && -n "$INPUT" ]]; then
  deny "bash-gate：stdin JSON 解析失败（fail-closed 拦截）。请重试或检查 hook 输入。"
fi

CMD="${CMD:-}"
CWD="${CWD:-$PWD}"
[ -n "$CMD" ] || exit 0

# ─── Phase 0.5: 人工总开关（最优先，覆盖核缺失保底）────────────────────
# 静默放行：不输出任何内容，与 Phase 2 无提示时的正常放行同形态，
# 不向 agent 暴露暂停态
if [[ -f "$GATE_PAUSE_FILE" ]]; then
  exit 0
fi

# ─── Phase 1: 调决策核 ───────────────────────────────────────────────────────
# 决策核缺失或执行失败时 fail-closed，避免部署断链/异常把安全检查降级成放行。
if [[ ! -f "$CORE" || ! -x "$CORE" ]]; then
  deny "bash-gate：gate-core.sh 未部署或不可执行（fail-closed 拦截）。请先运行 blue home。"
fi

if ! VERDICT="$(GATE_CWD="$CWD" bash "$CORE" bash "$CMD" 2>/dev/null)"; then
  deny "bash-gate：gate-core.sh 执行失败（fail-closed 拦截）。请检查 ~/.agents/gate-core.sh。"
fi

# ─── Phase 2: 行协议 → zcode 协议 ────────────────────────────────────────────
PARTS=()
while IFS=$'\t' read -r type payload; do
  case "$type" in
    BLOCK)
      deny "$payload"
      ;;
    AUTO_ALLOW)
      printf '{"decision":"allow"}\n'
      exit 0
      ;;
    REWRITTEN)
      PARTS+=("本机命令改写建议：${payload}（zcode 无法自动改写，如适用请手动改用）")
      ;;
    RM_HINT | NOTES | REDIRECT)
      PARTS+=("$payload")
      ;;
  esac
done <<<"$VERDICT"

if [[ ${#PARTS[@]} -gt 0 ]]; then
  ctx="$(
    IFS='; '
    echo "${PARTS[*]}"
  )"
  printf '{"additionalContext":%s}\n' "$(printf '%s' "$ctx" | jq -Rs .)"
fi
exit 0
