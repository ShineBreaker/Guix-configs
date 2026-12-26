# 课堂汇报 PPT：讲稿节拍同步

学校「汇报展示方案」常要求「每组 3-4 分钟」「不可以超时」——汇报人最容易在中间段落超时。
在 PPT 每页**右上角加时间戳提示**（⏱ 00:00–00:30），让汇报人抬头就能看到当前进度，
能显著降低超时机率。

```python
# PptxBuilder 添加方法
def add_page_header(slide, page_num, total, title, time_hint=None):
    # 顶部细色条
    add_rect(slide, 0, 0, SW, Inches(0.05), COLOR_PRIMARY)
    # 左标题
    add_text(slide, Inches(0.5), Inches(0.15), Inches(8), Inches(0.5),
             title, size=14, bold=True, color=COLOR_PRIMARY)
    # 右页码 + 时间提示
    add_text(slide, Inches(10.5), Inches(0.15), Inches(2.5), Inches(0.4),
             f"P{page_num} / {total}", size=11, color=COLOR_GRAY, align='right')
    if time_hint:
        add_text(slide, Inches(10.5), Inches(0.45), Inches(2.5), Inches(0.4),
                 f"⏱ {time_hint}", size=10, color=COLOR_ACCENT, bold=True, align='right')
```

**页数与节拍对应表**（3 分 30 秒讲稿为例）：

| 页码 | 内容 | 时间戳 | 讲稿段 |
|:---:|:---|:---:|:---|
| P2 | 实践方式（27/3/42 一图流） | ⏱ 00:00–00:30 | 开场 30 秒 |
| P3 | 三问题（三栏卡片） | ⏱ 00:30–01:00 | 问题 30 秒 |
| P4 | 三对策（三栏卡片） | ⏱ 01:00–02:00 | 对策 60 秒（重点） |
| P5 | 三启示（三层阶梯） | ⏱ 02:00–02:45 | 启示 45 秒 |
| P6 | 结语金句 | ⏱ 02:45–03:00 | 收尾 15 秒 |
| P7 | 谢谢 + 候补答疑 | — | 备用 |

**配色建议**：用主题文化色（花山岩画用赭红 + 土黄），配合米色背景与深蓝灰文字，学术感 + 民族文化感并存。
