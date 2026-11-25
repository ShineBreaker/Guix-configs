#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
#
# SPDX-License-Identifier: MIT

# edit-gate.sh — zcode PreToolUse hook for Write/Edit（协议适配器；判定语义
# 在 ~/.agents/gate-core.sh，本脚本只做协议转换）。
#   stdin  - {"tool_name","tool_input":{"file_path","content|new_string"},"cwd"}
#   stdout - {"additionalContext":"..."} | 空
#   exit   - 0 放行；2 = block（路径与敏感拦截统一 exit 2，见
#   docs/scripts/agents/zcode-hooks.md）。

set -uo pipefail

CORE="$HOME/.agents/gate-core.sh"
# 人工总开关固定路径（须在核缺失降级之前检查——gate-core.md）
GATE_PAUSE_FILE="/run/agent-gate.off"

deny() {
  printf '%s\n' "$1" >&2
  exit 2
}

# ─── Phase 0: 读 stdin，fail-closed 解析 ─────────────────────────────────────
# python3 缺失 → fail-closed（不静默跳过路径/敏感检查）
command -v python3 >/dev/null 2>&1 || deny "edit-gate：python3 不可用，无法解析输入（fail-closed 拦截）。"
INPUT="$(cat 2>/dev/null || true)"

eval "$(printf '%s' "$INPUT" | python3 -c "
import sys, json, shlex
try:
    d = json.load(sys.stdin)
except Exception:
    print('PARSE_FAIL=1')
    raise SystemExit
ti = d.get('tool_input') or {}
content = ti.get('content', '') or ti.get('new_string', '') or ''
if not isinstance(content, str):
    content = ''
print('FILE=' + shlex.quote(ti.get('file_path', '') or ''))
print('CONTENT=' + shlex.quote(content))
print('CWD=' + shlex.quote(d.get('cwd') or ''))
" 2>/dev/null || true)"

# JSON 非空但解析失败 → fail-closed
if [[ "${PARSE_FAIL:-}" == "1" && -n "$INPUT" ]]; then
  deny "edit-gate：stdin JSON 解析失败（fail-closed 拦截）。请重试或检查 hook 输入。"
fi

FILE="${FILE:-}"
CONTENT="${CONTENT:-}"
CWD="${CWD:-$PWD}"
[ -n "$FILE" ] || exit 0

# ─── Phase 0.5: 人工总开关（最优先）────────────────────────────────────
# 静默放行：不输出任何内容，与 Phase 2 无提示时的正常放行同形态，
# 不向 agent 暴露暂停态
if [[ -f "$GATE_PAUSE_FILE" ]]; then
  exit 0
fi

# ─── Phase 1: 调决策核（待检内容经 stdin 传入）──────────────────────────────
# 决策核缺失或执行失败时 fail-closed，避免路径/敏感检查静默失效。
if [[ ! -f "$CORE" || ! -x "$CORE" ]]; then
  deny "edit-gate：gate-core.sh 未部署或不可执行（fail-closed 拦截）。请先运行 blue home。"
fi

if ! VERDICT="$(printf '%s' "$CONTENT" | GATE_CWD="$CWD" bash "$CORE" edit "$FILE" 2>/dev/null)"; then
  deny "edit-gate：gate-core.sh 执行失败（fail-closed 拦截）。请检查 ~/.agents/gate-core.sh。"
fi

# ─── Phase 2: 行协议 → zcode 协议 ────────────────────────────────────────────
HINTS=()
while IFS=$'\t' read -r type payload; do
  case "$type" in
    BLOCK | SENSITIVE)
      deny "$payload"
      ;;
    HINT)
      HINTS+=("$payload")
      ;;
  esac
done <<<"$VERDICT"

if [[ ${#HINTS[@]} -gt 0 ]]; then
  ctx="$(
    IFS='; '
    echo "${HINTS[*]}"
  )"
  printf '{"additionalContext":%s}\n' "$(printf '%s' "$ctx" | jq -Rs .)"
fi
exit 0
