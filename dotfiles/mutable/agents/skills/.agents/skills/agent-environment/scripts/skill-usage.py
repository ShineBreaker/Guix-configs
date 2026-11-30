#!/usr/bin/env python3
"""Skill usage audit from local agent session logs.

Counts *real activations*: a session counts only when a tool call's arguments
name a skill's SKILL.md. Skill descriptions appear in every system prompt, so
plain text search is not evidence of use.

Usage:
    python3 skill-usage.py [--days 90] [--root DIR ...]

Default roots cover Cindy/pi, pi state, Codex, DSH and opencode JSONL stores.
Output is a table sorted by session count, plus a zero-use list.
"""
import argparse
import collections
import datetime as dt
import glob
import json
import os
import re

HOME = os.path.expanduser("~")
DEFAULT_ROOTS = [
    f"{HOME}/.config/Cindy",
    f"{HOME}/.local/state/pi",
    f"{HOME}/.config/codex",
    f"{HOME}/.local/share/dsh",
    f"{HOME}/.local/share/opencode",
]
PAT = re.compile(r"skills/([A-Za-z0-9_.-]+)/SKILL\.md")
TOOL_TYPES = {"toolCall", "function_call", "custom_tool_call", "local_shell_call"}


def iter_jsonl(path):
    try:
        with open(path, encoding="utf8", errors="ignore") as fh:
            for line in fh:
                if ".md" not in line and "tool" not in line:
                    continue
                try:
                    yield json.loads(line)
                except json.JSONDecodeError:
                    continue
    except OSError:
        return


def tool_args(record):
    msg = record.get("message") or {}
    content = msg.get("content")
    if isinstance(content, list):
        for item in content:
            if isinstance(item, dict) and item.get("type") in TOOL_TYPES:
                yield item.get("arguments") or {}
    payload = record.get("payload") or {}
    if payload.get("type") in TOOL_TYPES:
        yield payload.get("arguments") or payload.get("action") or {}


def scan(root, since, stats):
    for path in glob.glob(os.path.join(root, "**", "*.jsonl"), recursive=True):
        try:
            mtime = dt.datetime.fromtimestamp(os.path.getmtime(path)).date()
        except OSError:
            continue
        if mtime < since:
            continue
        seen = set()
        for record in iter_jsonl(path):
            ts = str(record.get("timestamp", ""))[:10]
            for args in tool_args(record):
                text = json.dumps(args, ensure_ascii=False)
                for name in set(PAT.findall(text)):
                    if name.isdigit():
                        continue
                    if name not in seen:
                        seen.add(name)
                        stats[name]["sessions"] += 1
                    stats[name]["calls"] += 1
                    stats[name]["last"] = max(stats[name]["last"], ts)


def installed():
    base = f"{HOME}/.agents/skills"
    if not os.path.isdir(base):
        return []
    return sorted(
        d for d in os.listdir(base)
        if os.path.isfile(os.path.join(base, d, "SKILL.md"))
    )


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--days", type=int, default=90)
    ap.add_argument("--root", action="append", default=[])
    opts = ap.parse_args()

    since = dt.date.today() - dt.timedelta(days=opts.days)
    stats = collections.defaultdict(lambda: {"sessions": 0, "calls": 0, "last": ""})
    for root in opts.root or DEFAULT_ROOTS:
        if os.path.isdir(root):
            scan(root, since, stats)

    print(f"{'skill':38s}{'sess':>5s}{'calls':>6s}  last")
    for name, row in sorted(stats.items(), key=lambda kv: (-kv[1]["sessions"], kv[0])):
        print(f"{name:38s}{row['sessions']:5d}{row['calls']:6d}  {row['last']}")

    unused = [n for n in installed() if n not in stats]
    print(f"\n零调用（{len(unused)}）: {', '.join(unused) if unused else '—'}")
    print(f"窗口: 最近 {opts.days} 天；仅统计工具调用参数，不含系统提示里的技能清单。")


if __name__ == "__main__":
    main()
