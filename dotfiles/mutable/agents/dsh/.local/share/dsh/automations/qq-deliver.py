#!/usr/bin/env python3
"""把一份 Markdown 报告投递到 dsh-im 已保存的主动投递目标（QQ 私聊）。

超过阈值的长报告先渲染成图片再发，聊天流里只占一张缩略图；
渲染或发送失败一律回退纯文本，内容不能丢。

图片走 HTML + chromium 截图（与 twitter-digest 同一套字体与渲染路径）：
标题、列表、表格、引用、代码块都真正排版，彩色 emoji 也能显示。
早先用 rsvg 渲染等宽 SVG，markdown 标记只能剥掉不能渲染，表格和列表
全是原文竖线破折号，彩色 emoji 掉成黑白轮廓，故废弃。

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
import urllib.request

# 配置跟着脚本走：仓库源与 stow 部署位（软链）解析到同一份文件
CFG = pathlib.Path(__file__).resolve().parent / "qq-target.json"

WIDTH = 760
PADDING_X = 36
PADDING_Y = 32
MAX_IMAGE_HEIGHT = 5_000
MAX_IMAGES = 3
# chromium 画布高度：内容超了会被静默截断，截图后检查底边非白即回退纯文本
PAGE_HEIGHT = 60_000
FONT_STACK = ('"Sarasa Gothic SC","Noto Sans CJK SC","Source Han Sans SC",'
              '"Noto Color Emoji",sans-serif')
MONO_STACK = '"Sarasa Mono CL","Noto Sans Mono CJK SC",monospace'
BACKGROUND = "#ffffff"
DEFAULT_IMAGE_THRESHOLD = 300

HTML_TPL = """<!DOCTYPE html>
<html lang="zh"><head><meta charset="utf-8"><style>
*{box-sizing:border-box;margin:0;padding:0}
body{width:@WIDTH@px;background:@bg@;color:#2d333b;
  font-family:@SANS@;font-size:@FONT@px;line-height:1.62;
  padding:@PADY@px @PADX@px;-webkit-font-smoothing:antialiased}
h1{font-size:29px;line-height:1.35;color:#111827;margin:0 0 16px;
  padding-bottom:12px;border-bottom:2px solid #4a6d8c}
h2{font-size:25px;line-height:1.3;color:#111827;margin:26px 0 12px;
  padding-left:14px;border-left:4px solid #4a6d8c}
h3{font-size:22px;line-height:1.35;color:#111827;margin:20px 0 10px}
h4,h5,h6{font-size:21px;color:#111827;margin:16px 0 8px}
p{margin:0 0 12px}
ul,ol{margin:0 0 12px;padding-left:24px}
ul ul,ol ul,ul ol,ol ol{margin:6px 0 0}
li{margin-bottom:5px}
li>strong,li>b{color:#111827}
strong{color:#111827}
blockquote{margin:0 0 14px;padding:8px 14px;background:#f6f7f8;
  border-left:3px solid #c9d2db;color:#55606b;font-size:19px}
code{font-family:@MONO@;font-size:18px;background:#f2f4f6;
  padding:1px 5px;border-radius:3px}
pre{margin:0 0 14px;padding:12px 14px;background:#f6f7f8;border-radius:6px;
  white-space:pre-wrap;word-break:break-all}
pre code{background:none;padding:0;font-size:17px;line-height:1.5}
table{border-collapse:collapse;width:100%;margin:0 0 16px;font-size:18px}
th,td{border:1px solid #dfe3e8;padding:8px 10px;text-align:left;
  vertical-align:top;line-height:1.45;word-break:break-word}
th{background:#f2f5f8;color:#111827;white-space:nowrap}
tr:nth-child(even) td{background:#fbfcfd}
hr{border:none;border-top:1px solid #e3e7eb;margin:16px 0}
a{color:#1b4f7a;text-decoration:none;border-bottom:1px solid #dde3ea}
</style></head><body>
@BODY@
</body></html>"""

TABLE_SEP = re.compile(r"^\|?[\s:|-]+\|?$")
HEADING = re.compile(r"^(#{1,6})\s+(.*)$")
BULLET = re.compile(r"^[-*+]\s+(.+)$")
NUMBERED = re.compile(r"^\d+[.)]\s+(.+)$")
RULE = re.compile(r"^(?:-{3,}|\*{3,}|_{3,})$")


def escape_xml(value: str) -> str:
    return (value.replace("&", "&amp;").replace("<", "&lt;")
            .replace(">", "&gt;"))


def inline_md(text: str) -> str:
    """行内标记 -> HTML。链接先于其余规则，粗体先于斜体。"""
    s = escape_xml(text)
    s = re.sub(r"!\[([^\]]*)\]\([^)]*\)", r"\1", s)
    s = re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)", r'<a href="\2">\1</a>', s)
    s = re.sub(r"`([^`]+)`", r"<code>\1</code>", s)
    s = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", s)
    s = re.sub(r"(?<![*\w])\*([^*\n]+)\*(?![*\w])", r"<em>\1</em>", s)
    s = re.sub(r"~~(.+?)~~", r"<del>\1</del>", s)
    return s


def table_cells(line: str) -> list[str]:
    row = line.strip()
    if row.startswith("|"):
        row = row[1:]
    if row.endswith("|"):
        row = row[:-1]
    return [cell.strip() for cell in row.split("|")]


def render_list(items: list[tuple[int, str]], ordered: bool) -> str:
    """一层缩进就够：缩进项挂成子列表，视觉上缩进，Chromium 容忍 ul 嵌 ul。"""
    tag = "ol" if ordered else "ul"
    out: list[str] = []
    open_sub = False
    for indent, text in items:
        if indent > 0:
            if not open_sub:
                out.append(f"<{tag}>")
                open_sub = True
            out.append(f"<li>{inline_md(text)}</li>")
        else:
            if open_sub:
                out.append(f"</{tag}>")
                open_sub = False
            out.append(f"<li>{inline_md(text)}</li>")
    if open_sub:
        out.append(f"</{tag}>")
    return f"<{tag}>" + "".join(out) + f"</{tag}>"


def starts_block(stripped: str, following: str = "") -> bool:
    return bool(
        stripped.startswith("```") or stripped.startswith("|")
        or stripped.startswith(">") or HEADING.match(stripped)
        or BULLET.match(stripped) or NUMBERED.match(stripped)
        or RULE.match(stripped))


def md_to_html(text: str) -> str:
    """块级 markdown -> HTML：标题/列表/表格/引用/代码块/分隔线/段落。"""
    lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    out: list[str] = []
    i, total = 0, len(lines)
    while i < total:
        raw = lines[i]
        stripped = raw.strip()
        if not stripped:
            i += 1
            continue
        if stripped.startswith("```"):
            i += 1
            body: list[str] = []
            while i < total and not lines[i].strip().startswith("```"):
                body.append(lines[i])
                i += 1
            i += 1  # 跳过收尾的 ```
            out.append(f"<pre><code>{escape_xml(chr(10).join(body))}</code></pre>")
            continue
        if (stripped.startswith("|") and i + 1 < total
                and TABLE_SEP.match(lines[i + 1].strip())
                and "-" in lines[i + 1]):
            header = table_cells(stripped)
            i += 2
            rows: list[list[str]] = []
            while i < total and lines[i].strip().startswith("|"):
                rows.append(table_cells(lines[i]))
                i += 1
            head = "".join(f"<th>{inline_md(c)}</th>" for c in header)
            body = "".join(
                "<tr>" + "".join(f"<td>{inline_md(c)}</td>" for c in row) + "</tr>"
                for row in rows)
            out.append(f"<table><thead><tr>{head}</tr></thead>"
                       f"<tbody>{body}</tbody></table>")
            continue
        heading = HEADING.match(stripped)
        if heading:
            level = min(len(heading.group(1)), 3)
            out.append(f"<h{level}>{inline_md(heading.group(2))}</h{level}>")
            i += 1
            continue
        if RULE.match(stripped):
            out.append("<hr>")
            i += 1
            continue
        bullet = BULLET.match(stripped)
        numbered = NUMBERED.match(stripped)
        if bullet or numbered:
            ordered = numbered is not None
            pattern = NUMBERED if ordered else BULLET
            items: list[tuple[int, str]] = []
            while i < total:
                row = lines[i]
                row_stripped = row.strip()
                m = pattern.match(row_stripped)
                if not m:
                    break
                indent = len(row) - len(row.lstrip())
                items.append((indent, m.group(1)))
                i += 1
            out.append(render_list(items, ordered))
            continue
        if stripped.startswith(">"):
            quoted: list[str] = []
            while i < total and lines[i].strip().startswith(">"):
                quoted.append(lines[i].strip().lstrip(">").strip())
                i += 1
            out.append("<blockquote>"
                       + "<br>".join(inline_md(q) for q in quoted)
                       + "</blockquote>")
            continue
        para: list[str] = []
        while i < total:
            row_stripped = lines[i].strip()
            if not row_stripped or starts_block(row_stripped):
                break
            para.append(row_stripped)
            i += 1
        if para:
            out.append("<p>" + "<br>".join(inline_md(p) for p in para) + "</p>")
        else:
            i += 1  # 兜底：任何没被上面分支吃掉的行都不许原地打转
    return "\n".join(out)


def find_chromium() -> pathlib.Path | None:
    candidates = sorted(pathlib.Path("/gnu/store").glob("*/bin/chromium"))
    return candidates[0] if candidates else None


def fontconfig_env(work: pathlib.Path) -> dict:
    """chromium 只认 FONTCONFIG_FILE，而 Guix 上没有 /etc/fonts/fonts.conf。

    基础配置在 profile 里，可它只扫 DejaVu：中文（Sarasa）与彩色 emoji
    （Noto Color Emoji）都在 profile/share/fonts，必须显式加进去，
    否则 emoji 掉成黑白轮廓或缺字形。
    """
    if os.environ.get("FONTCONFIG_FILE"):
        return {}
    extra = sorted(pathlib.Path("/gnu/store").glob(
        "*-font-adobe-source-han-serif-*/share/fonts"))
    profile = pathlib.Path.home() / ".guix-home/profile"
    fonts_dir = profile / "share/fonts"
    if fonts_dir.is_dir():
        extra.append(fonts_dir)
    base = profile / "etc/fonts/fonts.conf"
    cache = work / "fc-cache"
    cache.mkdir(parents=True, exist_ok=True)
    conf = work / "fonts.conf"
    dirs = "".join(f"  <dir>{d}</dir>\n" for d in extra)
    include = (f'  <include ignore_missing="yes">{base}</include>\n'
               if base.is_file() else "")
    conf.write_text(
        '<?xml version="1.0"?>\n'
        '<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">\n'
        "<fontconfig>\n" + dirs + include
        + f"  <cachedir>{cache}</cachedir>\n</fontconfig>\n",
        encoding="utf-8")
    return {"FONTCONFIG_FILE": str(conf)}


def _is_blank_row(pixels, width: int, y: int) -> bool:
    return all(sum(pixels[x, y]) >= 750 for x in range(0, width, 7))


def _trim_bottom(image):
    pixels = image.load()
    width, height = image.size
    last = height - 1
    while last > 0 and _is_blank_row(pixels, width, last):
        last -= 1
    return image.crop((0, 0, width, min(last + 40, height)))


def _cut_at(image, start: int, limit: int) -> int:
    """从 limit 向上回退到空白行，避免把一行字切成两半。"""
    pixels = image.load()
    width = image.width
    floor = max(start + MAX_IMAGE_HEIGHT // 2, start + 1)
    for y in range(limit - 1, floor, -1):
        if _is_blank_row(pixels, width, y):
            return y + 1
    return limit


def split_pages(png_path: pathlib.Path, outdir: pathlib.Path) -> list[pathlib.Path]:
    from PIL import Image
    image = _trim_bottom(Image.open(png_path).convert("RGB"))
    width, height = image.size
    pages = []
    start = 0
    while start < height:
        end = min(start + MAX_IMAGE_HEIGHT, height)
        if end < height:
            end = _cut_at(image, start, end)
        path = outdir / f"page-{len(pages) + 1}.png"
        image.crop((0, start, width, end)).save(path)
        pages.append(path)
        start = end
    return pages


def render_images(text: str, outdir: pathlib.Path) -> tuple[list[pathlib.Path], int]:
    """渲染成 1..MAX_IMAGES 张 PNG。返回 (路径列表, 是否有内容未显示)。"""
    chrome = find_chromium()
    if chrome is None:
        return [], 0
    html = (HTML_TPL.replace("@BODY@", md_to_html(text))
            .replace("@WIDTH@", str(WIDTH))
            .replace("@FONT@", "21")
            .replace("@PADX@", str(PADDING_X))
            .replace("@PADY@", str(PADDING_Y))
            .replace("@SANS@", FONT_STACK)
            .replace("@MONO@", MONO_STACK)
            .replace("@bg@", BACKGROUND))
    html_path = outdir / "report.html"
    html_path.write_text(html, encoding="utf-8")
    png_path = outdir / "report.png"
    env = {**os.environ, **fontconfig_env(outdir)}
    user_data = outdir / "chromium"
    user_data.mkdir(parents=True, exist_ok=True)
    try:
        subprocess.run(
            [str(chrome), "--headless=new", "--no-sandbox", "--disable-gpu",
             "--hide-scrollbars", f"--screenshot={png_path}",
             f"--user-data-dir={user_data}",
             f"--window-size={WIDTH},{PAGE_HEIGHT}", f"file://{html_path}"],
            check=True, capture_output=True, timeout=240, env=env,
        )
    except (OSError, subprocess.SubprocessError):
        return [], 0
    if not png_path.is_file() or png_path.stat().st_size <= 1000:
        return [], 0
    pages = split_pages(png_path, outdir)
    return pages[:MAX_IMAGES], 1 if len(pages) > MAX_IMAGES else 0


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
                    notice += "，末尾部分未显示"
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
