#!/usr/bin/env python3
"""check-scheme-comments.py — 检查仓库自有 .scm 是否符合 AGENTS.md「Scheme 注释规范」。
文档：docs/scripts/repo/check-scheme-comments.md

用法：python3 tools/check-scheme-comments.py [文件...]（缺省检查全部受管文件）
退出码：有错误为 1；警告（标题或正文过长）不影响退出码。
"""

from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EXCLUDE = ("tmp/", ".automation-state/", "dotfiles/mutable/agents/skills/")
STRICT_PREFIX = ("lib/", "packages/", "machines/", "iso/", "guix-center/", "files/kernel/")
STRICT_FILES = {"config.scm", "home.scm", "machines.scm", "information.scm", "channels.scm", "manifest.scm"}
DEFINE_RE = re.compile(r"define")
MAX_TITLE, MAX_BODY, MARKER_RE = 10, 90, re.compile(r"^;; --- .+ ---$")


def lex(text: str):
    """返回 (comments, forms)。comment=(行, 列, 深度, 行尾?, 文本)；form=(起始行, 头符号)。"""
    comments, forms = [], []
    i, n, line, col0, depth = 0, len(text), 1, 0, 0
    line_has_code = False
    while i < n:
        c = text[i]
        if c == "\n":
            line, i, line_has_code = line + 1, i + 1, False
            col0 = i
        elif c in " \t\r":
            i += 1
        elif c == ";":
            j = text.find("\n", i)
            j = n if j < 0 else j
            comments.append((line, i - col0, depth, line_has_code, text[i:j].rstrip("\r")))
            i = j
        elif c == '"':
            i += 1
            while i < n and text[i] != '"':
                if text[i] == "\\":
                    i += 1
                if i < n and text[i] == "\n":
                    line += 1
                    col0 = i + 1
                i += 1
            i += 1
            line_has_code = True
        elif text.startswith("#|", i) or (i == 0 and text.startswith("#!")):
            close = "|#" if text[i + 1] == "|" else "!#"
            j = text.find(close, i + 2)
            j = n if j < 0 else j + 2
            for k in range(i, j):
                if text[k] == "\n":
                    line += 1
                    col0 = k + 1
            i = j
        elif text.startswith("#\\", i):
            i += 3
            while i < n and text[i].isalnum():
                i += 1
            line_has_code = True
        elif c in "([":
            if depth == 0:
                m = re.match(r"[(\[]\s*([^\s()\[\]]*)", text[i:])
                forms.append((line, m.group(1) if m else ""))
            depth += 1
            i += 1
            line_has_code = True
        elif c in ")]":
            depth -= 1
            i += 1
            line_has_code = True
        else:
            if depth == 0 and c not in "'`,@#~":
                pass
            i += 1
            line_has_code = True
    return comments, forms


def check(path: Path, rel: str):
    errs, warns = [], []
    text = path.read_text(encoding="utf-8")
    lines = text.split("\n")
    comments, forms = lex(text)
    strict = rel in STRICT_FILES or rel.startswith(STRICT_PREFIX)
    form_lines = {ln: head for ln, head in forms}
    first_form = forms[0][0] if forms else 10**9
    by_line = {c[0]: c for c in comments}

    def blank(ln):
        return not (1 <= ln <= len(lines)) or not lines[ln - 1].strip()

    # 顶层注释块（深度 0、独占一行、连续行）
    top = [c for c in comments if c[2] == 0 and not c[3]]
    blocks, cur = [], []
    for c in top:
        if cur and c[0] == cur[-1][0] + 1:
            cur.append(c)
        else:
            if cur:
                blocks.append(cur)
            cur = [c]
    if cur:
        blocks.append(cur)
    headed = set()
    for b in blocks:
        start, end = b[0][0], b[-1][0]
        if end + 1 in form_lines:
            headed.add(end + 1)
            if len(b) != 2:
                errs.append((start, f"顶层头部应恰好两行，实有 {len(b)} 行"))
                continue
            t, body = b[0][4], b[1][4]
            if not (t.startswith(";; ") and body.startswith(";; ") and not t.startswith(";;;") and not body.startswith(";;;")):
                errs.append((start, "头部须以 ';; ' 开头"))
                continue
            title, body = t[3:].strip(), body[3:].strip()
            if not title or not body:
                errs.append((start, "标题或正文为空"))
            if re.search(r"[。，；：.,;:]$", title):
                errs.append((start, "标题不带结尾标点"))
            if len(title) > MAX_TITLE:
                warns.append((start, f"标题 {len(title)} 字，过长"))
            if len(body) > MAX_BODY:
                warns.append((start, f"正文 {len(body)} 字，过长"))
            if not blank(start - 1):
                errs.append((start, "头部上方须空行"))
        elif end < first_form or start < first_form:
            if end >= first_form:
                errs.append((start, "文件头与首个表单之间须空行"))
        elif not (len(b) == 1 and MARKER_RE.match(b[0][4]) and len(lines) > 300):
            errs.append((start, "孤立顶层注释：删除或并入头部/配置项"))
    if strict:
        for ln, head in forms:
            if DEFINE_RE.match(head.lstrip("(")) and head.startswith("define") and ln not in headed:
                errs.append((ln, f"缺头部两行注释: ({head} ..."))
    # 内部注释
    for ln, col, depth, trailing, txt in comments:
        if depth == 0:
            continue
        if trailing:
            errs.append((ln, "不允许行尾注释"))
            continue
        if not txt.startswith(";; ") or txt.startswith(";;;"):
            errs.append((ln, "内部注释须以 ';; ' 开头"))
        if (ln + 1) in by_line and not by_line[ln + 1][3]:
            errs.append((ln, "内部注释不得连续多行"))
        elif blank(ln + 1):
            errs.append((ln, "内部注释须紧贴被说明项（下一行不得为空）"))
        elif lines[ln].lstrip()[:1] in (")", "]"):
            errs.append((ln, "内部注释后须有被说明项，不得紧邻闭括号"))
    return errs, warns


def targets(args):
    if args:
        return [Path(a).resolve().relative_to(ROOT).as_posix() for a in args]
    out = subprocess.run(["git", "ls-files", "-co", "--exclude-standard", "*.scm"], cwd=ROOT,
                         capture_output=True, text=True, check=True).stdout.split()
    return sorted(f for f in set(out) if not f.startswith(EXCLUDE) and (ROOT / f).is_file())


def main():
    nerr = 0
    for rel in targets(sys.argv[1:]):
        errs, warns = check(ROOT / rel, rel)
        for ln, m in sorted(errs):
            print(f"{rel}:{ln}: 错误: {m}")
        for ln, m in sorted(warns):
            print(f"{rel}:{ln}: 警告: {m}")
        nerr += len(errs)
    print(f"共 {nerr} 处错误", file=sys.stderr)
    return 1 if nerr else 0


if __name__ == "__main__":
    sys.exit(main())
