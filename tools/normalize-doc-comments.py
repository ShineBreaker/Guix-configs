#!/usr/bin/env python3
"""normalize-doc-comments.py — 把 define 上方的 `;;` 文档注释规范化成两行契约。

契约（Guix Center 卡片文档）：每个块最多两行，第一行是标题（2-8 字的名词短语），
第二行是单行正文。超过两行的块把正文全部合并进一行，不丢文字；标题由人工判断后
写在下面的 TITLES 表里，脚本不做机械截断。合并折行时中文之间不补空格（原折行
不是词边界），西文词际保留一个空格。

扫描范围：lib/**/*.scm、source/**/*.scm 与根的 config.scm / home.scm / apply.scm。
blueprint.scm、iso/、machines/、dotfiles/、tools/ 不在范围内。只处理顶格（行首无
缩进）的块——只有顶格块是顶层 define 的卡片文档；let 体内的缩进注释属于实现说明。

用法：
    python3 tools/normalize-doc-comments.py            # 改写 + 生成核对清单
    python3 tools/normalize-doc-comments.py --check     # 只报告，不写文件
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
CHECKLIST = Path("docs/migration/doc-comment-checklist.md")

TARGET_GLOBS = ("lib/**/*.scm", "source/**/*.scm")
TARGET_FILES = ("config.scm", "home.scm", "apply.scm")
EXCLUDED_PREFIXES = ("blueprint.scm", "iso/", "machines/", "dotfiles/", "tools/")

DEFINE_RE = re.compile(r"^\(define(?:-public|-syntax)?\s+\(?([^\s()]+)")
COMMENT_RE = re.compile(r"^;;[^;]")

# (相对路径, define 名) -> 标题。键用文件名而非行号，改写后仍然稳定。
TITLES: dict[tuple[str, str], str] = {
    ("lib/home/default-apps.scm", "%home-default-apps-services"): "默认应用表",
    ("lib/home/dotfiles.scm", "%home-dotfiles-links"): "静态配置包",
    ("lib/home/environment.scm", "%home-environment-variables"): "XDG 变量",
    ("lib/home/fonts.scm", "%home-font-services"): "字体回退",
    ("lib/shared/packages.scm", "blue-fix"): "blue 运行时",
    ("lib/system/boot.scm", "%system-bootloader"): "Limine 引导",
    ("lib/system/desktop.scm", "%system-desktop-modifications"): "桌面服务",
    ("lib/system/fs-services.scm", "%system-fs-services"): "/tmp 清理",
    ("lib/system/fs-services.scm", "%system-trash-utab-service"): "回收站挂载",
    ("lib/system/hardware.scm", "%system-udev-services"): "外设权限",
    ("lib/system/hardware.scm", "%system-tuned-service"): "tuned 服务",
    ("lib/system/hardware.scm", "%system-ppd-switch-service"): "电源档位联动",
    ("lib/system/hardware.scm", "%system-usb-autosuspend-udev"): "USB 自动挂起",
    ("lib/system/kernel.scm", "%system-initrd"): "initrd 微码",
    ("lib/system/kernel.scm", "%system-kernel-arguments"): "内核参数",
    ("lib/system/kernel.scm", "%system-kernel-loadable-modules"): "可加载模块",
    ("lib/system/kernel.scm", "%system-sysctl-services"): "sysctl 调优",
    ("lib/system/networking.scm", "%system-networking-services"): "网络栈",
    ("lib/system/services.scm", "%system-base-daemons"): "存储守护",
    ("lib/system/services.scm", "%system-machine-id-service"): "机器标识",
    ("lib/system/services.scm", "%system-xdg-dirs-service"): "XDG 目录",
    ("lib/system/substitutes.scm", "%system-substitute-services"): "二进制缓存源",
    ("lib/system/users.scm", "%system-users"): "系统账户",
    ("lib/system/users.scm", "%system-oo7-pam"): "oo7 服务",
    ("lib/system/virtualization.scm", "%system-virtualization-services"): "虚拟化",
}

# 首行是横幅的块（`—— 组装 ——`、`--- 磁盘拓扑 … ---`）：横幅去掉装饰后原样做
# 标题，正文只合并横幅之后的行。
BANNERS: set[tuple[str, str]] = {
    ("lib/shared/linux-cachyos.scm", "linux-cachyos"),
    ("source/information.scm", "%luks-uuid"),
}


def target_files(root: Path) -> list[Path]:
    found: list[Path] = []
    for pattern in TARGET_GLOBS:
        found.extend(root.glob(pattern))
    for name in TARGET_FILES:
        candidate = root / name
        if candidate.exists():
            found.append(candidate)
    wanted = {
        path.relative_to(root).as_posix(): path
        for path in found
        if not path.relative_to(root).as_posix().startswith(EXCLUDED_PREFIXES)
    }
    return [wanted[key] for key in sorted(wanted)]


def find_blocks(lines: list[str]) -> list[tuple[int, int, str]]:
    """返回 (起始下标, 结束下标[不含], define 名)，只认顶格且紧跟 define 的块。"""
    blocks: list[tuple[int, int, str]] = []
    index = 0
    while index < len(lines):
        line = lines[index]
        if not (COMMENT_RE.match(line) or line.rstrip() == ";;"):
            index += 1
            continue
        start = index
        while (
            index < len(lines)
            and lines[index].startswith(";;")
            and not lines[index].startswith(";;;")
        ):
            index += 1
        end = index
        follow = lines[end] if end < len(lines) else ""
        matched = DEFINE_RE.match(follow)
        if matched:
            blocks.append((start, end, matched.group(1)))
    return blocks


def merge_body(lines: list[str], drop_first: bool) -> str:
    """把折行拼回一行：中文之间不插空格（折行不是词边界），西文词际留一个空格。"""
    body = ""
    for line in lines[1:] if drop_first else lines:
        piece = re.sub(r"\s+", " ", line.strip()[2:].strip())
        if not piece:
            continue
        if not body:
            body = piece
        elif needs_space(body[-1], piece[0]):
            body += " " + piece
        else:
            body += piece
    return body


FULLWIDTH_PUNCT = "，。；：、（）「」『』【】《》〈〉“”‘’！？…—"


def is_wide(char: str) -> bool:
    return "\u4e00" <= char <= "\u9fff" or char in FULLWIDTH_PUNCT


def needs_space(left: str, right: str) -> bool:
    if right in FULLWIDTH_PUNCT or left in FULLWIDTH_PUNCT:
        return False
    return not (is_wide(left) and is_wide(right))


def banner_title(line: str) -> str:
    return re.sub(r"\s+", " ", line.strip()[2:]).strip().strip("—-").strip()


def block_title(rel: str, name: str, first_line: str, line_no: int) -> tuple[str, bool]:
    key = (rel, name)
    if key in BANNERS:
        return banner_title(first_line), True
    if key in TITLES:
        return TITLES[key], False
    raise SystemExit(f"缺少标题映射：{rel}:{line_no} define {name}")


def rewrite(text: str, rel: str) -> tuple[str, list[dict]]:
    trailing_newline = text.endswith("\n")
    lines = text.split("\n")
    if trailing_newline:
        lines.pop()
    entries: list[dict] = []
    for start, end, name in reversed(find_blocks(lines)):
        if end - start <= 2:
            continue
        title, banner = block_title(rel, name, lines[start], start + 1)
        body = merge_body(lines[start:end], banner)
        entries.append(
            {
                "line": start + 1,
                "define": name,
                "old": lines[start].strip()[2:].strip(),
                "title": title,
                "body": body,
            }
        )
        lines[start:end] = [f";; {title}", f";; {body}"]
    entries.reverse()
    result = "\n".join(lines) + ("\n" if trailing_newline else "")
    return result, entries


def skip_block_comment(text: str, index: int) -> int:
    depth = 0
    while index < len(text):
        if text.startswith("#|", index):
            depth += 1
            index += 2
        elif text.startswith("|#", index):
            depth -= 1
            index += 2
            if depth == 0:
                return index
        else:
            index += 1
    return len(text)


def code_only(text: str) -> str:
    """去掉 `;` 行注释与 `#| |#` 块注释，保留字符串与代码原文。"""
    out: list[str] = []
    index = 0
    while index < len(text):
        char = text[index]
        if char == ";":
            newline = text.find("\n", index)
            if newline < 0:
                break
            index = newline
            out.append("\n")
            index += 1
        elif char == '"':
            end = index + 1
            while end < len(text):
                if text[end] == "\\":
                    end += 2
                elif text[end] == '"':
                    end += 1
                    break
                else:
                    end += 1
            out.append(text[index:end])
            index = end
        elif text.startswith("#|", index):
            index = skip_block_comment(text, index)
        elif text.startswith("#\\", index):
            end = index + 2
            if end < len(text):
                first = text[end]
                end += 1
                if first.isalpha():
                    while end < len(text) and text[end].isalpha():
                        end += 1
            out.append(text[index:end])
            index = end
        else:
            out.append(char)
            index += 1
    return "".join(out)


def code_signature(text: str) -> str:
    """注释被剔除、空白被压掉后的代码指纹，用来确认改写只动了注释。"""
    return "".join(code_only(text).split())


def bracket_balance(text: str) -> int:
    depth = 0
    for char in code_only(text):
        if char == "(":
            depth += 1
        elif char == ")":
            depth -= 1
    return depth


def write_checklist(entries: list[dict], untouched: int) -> None:
    path = REPO_ROOT / CHECKLIST
    path.parent.mkdir(parents=True, exist_ok=True)
    rows = [
        "| 文件:行号 | define 名 | 原标题候选 | 新标题 | 合并后正文（前 80 字） |",
        "| --- | --- | --- | --- | --- |",
    ]
    for entry in entries:
        file_part, line = entry["file"], entry["line"]
        escape = lambda value: value.replace("|", "\\|")
        rows.append(
            "| `{}:{}` | `{}` | {} | {} | {} |".format(
                file_part,
                line,
                entry["define"],
                escape(entry["old"][:60]),
                escape(entry["title"]),
                escape(entry["body"][:80]),
            )
        )
    text = "\n".join(
        [
            "# 文档注释两行化核对清单",
            "",
            "`tools/normalize-doc-comments.py` 改写的块。每块的标题由人工判断后写进脚本的 `TITLES` 表，正文是原注释全部行去折行、压缩空白后的单行结果。",
            "",
            f"共处理 {len(entries)} 块；另有 {untouched} 块原本就不超过两行，未改动。",
            "",
            *rows,
            "",
            "## 标题待定",
            "",
            "`source/information.scm` 的横幅按约定保留原文做标题，长度超出 2-8 字的常规范围；如需缩短，改脚本 `TITLES` 表里对应项后重跑。",
            "",
        ]
    )
    path.write_text(text, encoding="utf-8")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="只报告，不写文件")
    args = parser.parse_args()

    entries: list[dict] = []
    failures: list[str] = []
    updated_texts: dict[str, str] = {}
    untouched = 0
    for path in target_files(REPO_ROOT):
        rel = path.relative_to(REPO_ROOT).as_posix()
        original = path.read_text(encoding="utf-8")
        untouched += sum(
            1 for start, end, _ in find_blocks(original.split("\n")) if end - start <= 2
        )
        updated, changed = rewrite(original, rel)
        updated_texts[rel] = updated
        for entry in changed:
            entry["file"] = rel
        entries.extend(changed)
        if not changed:
            continue
        if bracket_balance(original) != bracket_balance(updated):
            failures.append(
                f"{rel}: 括号平衡数变化（改前 {bracket_balance(original)}，改后 {bracket_balance(updated)}）"
            )
        if code_signature(original) != code_signature(updated):
            failures.append(f"{rel}: 注释之外的代码文本发生变化")
        if not args.check:
            path.write_text(updated, encoding="utf-8")

    entries.sort(key=lambda item: (item["file"], item["line"]))
    print(f"改写块数：{len(entries)}")
    for entry in entries:
        print(
            f"  {entry['file']}:{entry['line']} {entry['define']} -> {entry['title']}"
        )

    if args.check:
        print("--check：未写入任何文件")
    elif entries:
        write_checklist(entries, untouched)
        print(f"核对清单：{CHECKLIST}")
    else:
        print(f"没有需要改写的块，{CHECKLIST} 保持不变")

    leftovers = sum(
        1
        for text in updated_texts.values()
        for start, end, _ in find_blocks(text.split("\n"))
        if end - start > 2
    )
    print(f"仍超两行的块数：{leftovers}")
    for message in failures:
        print(f"校验失败：{message}", file=sys.stderr)

    if failures or leftovers:
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
