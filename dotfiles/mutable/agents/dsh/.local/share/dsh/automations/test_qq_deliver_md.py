#!/usr/bin/env python3
"""qq-deliver.py 的 markdown -> HTML 解析回归。

改 md_to_html / inline_md / 表格与列表分支后跑一次：
    python3 ~/.local/share/dsh/automations/test_qq_deliver_md.py
通过打印 qq-deliver md OK，失败抛 AssertionError。
渲染层的验证要跑 `qq-deliver.py --dry-run <report.md>`（真截图，慢）。
"""
import importlib.util
import pathlib
import sys

SRC = pathlib.Path.home() / ".local/share/dsh/automations/qq-deliver.py"
spec = importlib.util.spec_from_file_location("qqdeliver", SRC)
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

MD = """# 标题

> 一句话结论，含 `code` 与 **粗体**。

## 分组

- 第一项 **重点**
- 第二项
  - 子项 A
  - 子项 B
1. 有序一
2. 有序二

| 任务 | success | 判读 |
|---|---|---|
| jeans-issue-fixer | 2 | 正常 ✅ |
| guix-package-update-scanner | 0 | ⚠️ 超时 |

```bash
echo "保留原文 <tag>"
```

---

段落续行一
段落续行二，[链接](https://example.com)。
"""


def main() -> int:
    html = m.md_to_html(MD)
    assert "<h1>标题</h1>" in html, html
    assert "<h2>分组</h2>" in html, html
    assert "<blockquote>" in html and "<code>code</code>" in html, html
    assert "<strong>粗体</strong>" in html, html
    # 无序 + 嵌套 + 有序列表都成真列表，不残留 markdown 符号
    assert html.count("<ul>") == 2, html
    assert "<ol>" in html and "<li>有序二</li>" in html, html
    assert "<li>第一项 <strong>重点</strong></li>" in html, html
    # 表格：表头 + 数据行，分隔行不能当正文
    assert "<thead>" in html and html.count("<td>") == 6, html
    assert "| success |" not in html and "|---" not in html, html
    assert "正常 ✅" in html and "⚠️" in html, html
    # 代码块保留原文并转义
    assert "&lt;tag&gt;" in html and "<pre><code>" in html, html
    # 段落合并与链接
    assert "<a href=\"https://example.com\">链接</a>" in html, html
    assert "<hr>" in html, html
    for leftover in ("**", "|---|", "```", "| 任务 |"):
        assert leftover not in html, (leftover, html)

    # 空输入与纯文本不炸
    assert m.md_to_html("") == ""
    assert "<p>裸文本</p>" in m.md_to_html("裸文本")

    print("qq-deliver md OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
