#!/usr/bin/env python3
"""把一份 Markdown 报告投递到 dsh-im 已保存的主动投递目标（QQ 私聊）。

超过阈值的长报告先渲染成等宽长图再发，聊天流里只占一张缩略图；
渲染或发送失败一律回退纯文本，内容不能丢。

配置：与本脚本同目录的 qq-target.json（缺失即视为未配置）
    {"botId": "...", "targetId": "...", "baseUrl": "http://127.0.0.1:3080",
     "imageThreshold": 300}
    imageThreshold：正文超过这么多字符就转图片；0 或缺失默认 300，负数关闭。
用法：python3 qq-deliver.py [--dry-run] <report.md>
    --dry-run：只做配置检查与渲染，不发起任何投递请求。排查投递链路一律用它。
               真实目标就是用户的聊天窗口，探针发出去收不回。
输出：一行 JSON。exit 0=已投递，2=未配置目标，1=失败。
"""
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import unicodedata
import urllib.request

# 配置跟着脚本走：仓库源与 stow 部署位（软链）解析到同一份文件
CFG = pathlib.Path(__file__).resolve().parent / "qq-target.json"

# 渲染参数与 src/channels/qq/text-image.mjs 保持同一套网格，
# 这样定时任务的图片和以后可能的全局转图看起来是同一种东西。
WIDTH = 760
PADDING_X = 36
PADDING_Y = 32
FONT_SIZE = 26
MAX_IMAGE_HEIGHT = 5_000
MAX_IMAGES = 3
COLUMNS = (WIDTH - PADDING_X * 2) // (FONT_SIZE // 2)
FONT_FAMILY = "Sarasa Mono CL, Noto Sans Mono CJK SC, monospace"
BACKGROUND = "#ffffff"
DEFAULT_IMAGE_THRESHOLD = 300
BREAK_AFTER = set(" \t，。、；：！？,.;:!?)]）】」』")


def is_wide(char: str) -> bool:
    return unicodedata.east_asian_width(char) in ("W", "F")


HEADING_LINE = re.compile(r"^(?:={3,}.*={3,}|【.*】|#{1,6}\s+.*)$")
RULE_LINE = re.compile(r"^-{3,}$")


def classify(raw: str) -> str:
    """行类型：标题、分隔线、正文。靠结构字符判断，不猜语义。"""
    stripped = raw.strip()
    if RULE_LINE.match(stripped):
        return "rule"
    if HEADING_LINE.match(stripped):
        return "heading"
    return "body"


def strip_line(line: str) -> str:
    """Markdown 标记在图片里只会让排版变脏，能剥掉的都剥掉。"""
    if line.strip().startswith("```"):
        return ""
    line = re.sub(r"^ {0,3}#{1,6}\s+", "", line)
    line = re.sub(r"\*\*(.+?)\*\*", r"\1", line)
    line = re.sub(r"__(.+?)__", r"\1", line)
    line = re.sub(r"`([^`]+)`", r"\1", line)
    line = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", line)
    return line


def wrap_row(line: str) -> list[str]:
    if line == "":
        return [""]
    rows = []
    remaining = line
    while remaining:
        width = 0
        cut = 0
        for char in remaining:
            size = 2 if is_wide(char) else 1
            if width + size > COLUMNS:
                break
            width += size
            cut += 1
        if cut == 0:
            cut = 1
        if cut < len(remaining):
            floor = int(cut * 0.6)
            for index in range(cut - 1, floor - 1, -1):
                if remaining[index] in BREAK_AFTER:
                    cut = index + 1
                    break
        rows.append(remaining[:cut].rstrip())
        remaining = remaining[cut:].lstrip()
    return rows or [""]


def prepare_rows(text: str) -> list[dict]:
    rows = []
    for raw in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        kind = classify(raw)
        if kind == "rule":
            rows.append({"kind": "rule", "text": ""})
            continue
        line = strip_line(raw)
        if kind == "heading":
            # `=== 标题 ===` 的等号只是 markdown 的强调手段，色条已经承担了这个角色
            line = line.strip()
            if line.startswith("===") and line.endswith("==="):
                line = line.strip("=").strip()
        for piece in wrap_row(line):
            rows.append({"kind": kind, "text": piece})
    return rows


def escape_xml(value: str) -> str:
    return (value.replace("&", "&amp;").replace("<", "&lt;")
            .replace(">", "&gt;").replace('"', "&quot;"))


def row_height(row: dict) -> int:
    return {"heading": 48, "rule": 34}.get(row["kind"], 42)


def layout_height(rows: list[dict]) -> int:
    y = PADDING_Y
    for index, row in enumerate(rows):
        if row["kind"] == "heading" and index > 0:
            y += 14
        y += row_height(row)
    return y + PADDING_Y


def build_svg(rows: list[dict], page: int = 1, pages: int = 1) -> str:
    height = layout_height(rows)
    parts = []
    y = PADDING_Y
    for index, row in enumerate(rows):
        kind = row["kind"]
        if kind == "heading":
            if index > 0:
                y += 14
            # 左侧竖色条替代纯加粗：不依赖字体变体，缩略图里也能看出层级
            parts.append(
                f'<rect x="{PADDING_X - 16}" y="{y + 2}" width="4" height="30" rx="2" fill="#4a6d8c"/>')
            parts.append(
                f'<text x="{PADDING_X}" y="{y + 30}" font-size="30" font-weight="bold" '
                f'fill="#111827">{escape_xml(row["text"])}</text>')
            y += 48
        elif kind == "rule":
            y += 14
            parts.append(
                f'<line x1="{PADDING_X}" y1="{y}" x2="{WIDTH - PADDING_X}" y2="{y}" '
                f'stroke="#d8dee4" stroke-width="1"/>')
            y += 20
        else:
            if row["text"] != "":
                parts.append(
                    f'<text x="{PADDING_X}" y="{y + 26}" font-size="{FONT_SIZE}" '
                    f'fill="#2d333b">{escape_xml(row["text"])}</text>')
            y += 42
    if pages > 1:
        parts.append(
            f'<text x="{WIDTH - PADDING_X}" y="{height - 10}" font-size="20" '
            f'text-anchor="end" fill="#9aa4af">{page}/{pages}</text>')
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{WIDTH}" height="{height}">'
        f'<rect width="100%" height="100%" fill="{BACKGROUND}"/>'
        f'<g font-family="{FONT_FAMILY}">{"".join(parts)}</g></svg>'
    )


def fontconfig_env() -> dict:
    """sharp/rsvg 走的 fontconfig 在 Guix 上没有 /etc/fonts/fonts.conf，必须显式指路。"""
    env = dict(os.environ)
    if env.get("FONTCONFIG_FILE"):
        return env
    for candidate in (pathlib.Path.home() / ".guix-home/profile/etc/fonts/fonts.conf",
                      pathlib.Path("/etc/fonts/fonts.conf")):
        if candidate.is_file():
            env["FONTCONFIG_FILE"] = str(candidate)
            break
    return env


def chunk_rows(rows: list[dict], max_height: int = MAX_IMAGE_HEIGHT) -> list[list[dict]]:
    """按真实排版高度切片，避免整行数估算导致某张图超上限。"""
    chunks = []
    current = []
    height = PADDING_Y * 2
    for row in rows:
        extra = row_height(row) + (14 if row["kind"] == "heading" and current else 0)
        if current and height + extra > max_height:
            chunks.append(current)
            current = []
            height = PADDING_Y * 2
            extra = row_height(row)
        current.append(row)
        height += extra
    if current:
        chunks.append(current)
    return chunks


def render_images(text: str, outdir: pathlib.Path) -> tuple[list[pathlib.Path], int]:
    """渲染成 1..MAX_IMAGES 张 PNG。返回 (路径列表, 未显示的剩余行数)。"""
    rows = prepare_rows(text)
    if not rows:
        return [], 0
    chunks = chunk_rows(rows)
    env = fontconfig_env()
    images = []
    for index, chunk in enumerate(chunks[:MAX_IMAGES]):
        svg_path = outdir / f"report-{index}.svg"
        png_path = outdir / f"report-{index}.png"
        svg_path.write_text(
            build_svg(chunk, page=index + 1, pages=min(len(chunks), MAX_IMAGES)),
            encoding="utf-8")
        try:
            subprocess.run(
                ["rsvg-convert", "-o", str(png_path), str(svg_path)],
                check=True, capture_output=True, env=env, timeout=30,
            )
        except (OSError, subprocess.SubprocessError):
            return [], 0
        if not png_path.is_file() or png_path.stat().st_size == 0:
            return [], 0
        images.append(png_path)
    omitted = sum(len(chunk) for chunk in chunks[MAX_IMAGES:])
    return images, omitted


def post(base: str, path: str, payload: dict, timeout: int = 60,
         dry: bool = False) -> dict:
    if dry:
        return {"sent": True, "dryRun": True, "endpoint": path,
                "path": payload.get("path"),
                "text": (payload.get("text") or "")[:60]}
    req = urllib.request.Request(
        base + path,
        data=json.dumps(payload).encode(),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode() or "{}")


def main() -> int:
    flags = {arg for arg in sys.argv[1:] if arg.startswith("--")}
    reports = [arg for arg in sys.argv[1:] if not arg.startswith("--")]
    if flags - {"--dry-run"} or len(reports) != 1:
        print(json.dumps({"sent": False,
                          "reason": "usage: qq-deliver.py [--dry-run] <report.md>"}))
        return 1
    dry = "--dry-run" in flags
    report = pathlib.Path(reports[0])
    if not report.is_file():
        print(json.dumps({"sent": False, "reason": "report-not-found", "path": str(report)}))
        return 1
    text = report.read_text(encoding="utf-8")
    if not text.strip():
        print(json.dumps({"sent": False, "reason": "empty-report"}))
        return 1
    if not CFG.is_file():
        print(json.dumps({"sent": False, "reason": "no-target", "config": str(CFG)}))
        return 2
    cfg = json.loads(CFG.read_text(encoding="utf-8"))
    base = cfg.get("baseUrl", "http://127.0.0.1:3080").rstrip("/")
    target = {"botId": cfg["botId"], "targetId": cfg["targetId"]}

    raw_threshold = cfg.get("imageThreshold", DEFAULT_IMAGE_THRESHOLD)
    try:
        threshold = int(raw_threshold)
    except (TypeError, ValueError):
        threshold = DEFAULT_IMAGE_THRESHOLD

    if threshold > 0 and len(text) > threshold:
        # 图片必须落在报告同目录：定时任务的 bash 跑在文件沙箱里，每次调用的
        # /tmp 相互独立，而真正读取图片的是宿主进程，看不到那里的文件。
        for stale in report.parent.glob(".qq-render-*"):
            shutil.rmtree(stale, ignore_errors=True)
        outdir = report.parent / f".qq-render-{os.getpid()}"
        try:
            outdir.mkdir(parents=True, exist_ok=True)
            images, omitted = render_images(text, outdir)
            if images:
                notice = f"报告较长，已转为 {len(images)} 张图片"
                if omitted:
                    notice += f"，末尾约 {omitted} 行未显示"
                sent = 0
                try:
                    for index, image in enumerate(images):
                        # 服务端按自身 cwd 解析 path，相对路径会 400：一律传绝对路径
                        payload = {**target, "path": str(image.resolve())}
                        if index == 0:
                            payload["text"] = notice + "。"
                        out = post(base, "/api/dsh-im/delivery/media", payload,
                                   dry=dry)
                        if out.get("sent") is not True:
                            break
                        sent += 1
                except Exception as exc:  # noqa: BLE001 - 报告失败原因，不吞掉
                    print(json.dumps({"sent": False, "reason": "request-failed",
                                      "detail": str(exc), "images": sent}))
                    return 1
                if sent == len(images):
                    print(json.dumps({"sent": True, "images": sent,
                                      **({"dryRun": True} if dry else {})}))
                    return 0
                if sent > 0:
                    print(json.dumps({"sent": True, "images": sent, "partial": True}))
                    return 0
                # 一张都没出去：继续走文本，内容不能丢
        finally:
            shutil.rmtree(outdir, ignore_errors=True)

    if dry:
        print(json.dumps({"sent": True, "dryRun": True, "chars": len(text),
                          "endpoint": "/api/dsh-im/delivery/messages"}))
        return 0
    payload = json.dumps({
        "botId": cfg["botId"],
        "targetId": cfg["targetId"],
        "text": text,
        "format": "markdown",
    }).encode()
    req = urllib.request.Request(
        base + "/api/dsh-im/delivery/messages",
        data=payload,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            out = json.loads(resp.read().decode() or "{}")
    except Exception as exc:  # noqa: BLE001 - 报告失败原因，不吞掉
        print(json.dumps({"sent": False, "reason": "request-failed", "detail": str(exc)}))
        return 1
    if out.get("sent") is True:
        print(json.dumps({"sent": True}))
        return 0
    print(json.dumps({"sent": False, "reason": "rejected", "response": out}))
    return 1


if __name__ == "__main__":
    sys.exit(main())
