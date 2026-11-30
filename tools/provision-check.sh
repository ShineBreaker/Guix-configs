#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
# SPDX-License-Identifier: MIT

# provision-check.sh — 装机前/后只读核对（不写盘）
#
# 对照 source/information.scm 的磁盘拓扑，检查目标挂载点的分区、子卷与 UUID
# 是否对齐。只报告差异，不修复；修复靠 docs/operations/machine-provision.md。
#
# 用法：./tools/provision-check.sh [挂载点，默认 /mnt]

set -uo pipefail

TARGET="${1:-/mnt}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INFO="$REPO_ROOT/source/information.scm"

fail=0
warn=0

say()  { printf '%s\n' "$*"; }
ok()   { printf '  [OK]   %s\n' "$*"; }
bad()  { printf '  [FAIL] %s\n' "$*"; fail=$((fail+1)); }
note() { printf '  [WARN] %s\n' "$*"; warn=$((warn+1)); }

# 从 information.scm 取 "(define %name \"值\")" 的字面量
scm_value() {
    grep -oE "\(define %$1 \"[^\"]*\"" "$INFO" 2>/dev/null \
        | head -1 | sed -E 's/.*"([^"]*)"/\1/'
}

# 从 %btrfs-subvolumes 块取左列子卷名
scm_subvolumes() {
    awk '/\(define %btrfs-subvolumes/,/^\)/' "$INFO" \
        | grep -oE '^\s+\("[^"]+"' | sed -E 's/^\s+\("//; s/"$//'
}

say "== 目标: $TARGET =="
[ -d "$TARGET" ] || { bad "挂载点不存在: $TARGET"; say "结论: 未就绪"; exit 1; }
[ -r "$INFO" ]   || { bad "找不到 $INFO"; exit 1; }

say ""
say "== 拓扑字段 =="
for key in luks-uuid luks-mapper esp-uuid swap-uuid btrfs-label btrfs-uuid; do
    v="$(scm_value "$key")"
    if [ -n "$v" ]; then ok "$key = $v"; else bad "$key 缺失或非字面量"; fi
done

say ""
say "== 挂载与文件系统 =="
fstype="$(findmnt -no FSTYPE --target "$TARGET" 2>/dev/null || true)"
[ "$fstype" = "btrfs" ] && ok "$TARGET 是 btrfs" || bad "$TARGET 文件系统为 '${fstype:-未知}'，期望 btrfs"

say ""
say "== 子卷 =="
missing=0
while IFS= read -r sub; do
    [ -n "$sub" ] || continue
    if [ -d "$TARGET/$sub" ] || [ -e "$TARGET/$sub" ]; then
        :
    else
        bad "缺少子卷: $sub"
        missing=$((missing+1))
    fi
done < <(scm_subvolumes)
[ "$missing" -eq 0 ] && ok "子卷表齐全（$(scm_subvolumes | wc -l) 条）"

say ""
say "== UUID 对版（按 /dev/disk/by-uuid） =="
check_uuid() {
    label="$1"; uuid="$2"; expect="$3"
    [ -n "$uuid" ] || { bad "$label UUID 未设置"; return; }
    if [ -e "/dev/disk/by-uuid/$uuid" ]; then
        ok "$label UUID 存在: $uuid"
    elif [ "$expect" = "allow-missing" ]; then
        note "$label UUID 本机不存在（新盘未创建时正常）: $uuid"
    else
        bad "$label UUID 不存在: $uuid"
    fi
}
check_uuid LUKS "$(scm_value luks-uuid)" allow-missing
check_uuid ESP  "$(scm_value esp-uuid)"  allow-missing
check_uuid swap "$(scm_value swap-uuid)" allow-missing

say ""
say "== 首启必要目录 =="
[ -d "$TARGET/var/lib/accounts" ] \
    && ok "var/lib/accounts 存在" \
    || note "var/lib/accounts 不存在：首次开机前需创建并写入密码哈希"

say ""
if [ "$fail" -eq 0 ]; then
    say "结论: 通过${warn:+（$warn 条提示）}"
    exit 0
else
    say "结论: $fail 项未通过，$warn 项提示"
    exit 1
fi
