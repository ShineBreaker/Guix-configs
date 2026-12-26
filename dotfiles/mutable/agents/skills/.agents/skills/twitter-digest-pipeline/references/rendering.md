# 渲染、排版与验收

## 排版与渲染

- 渲染细节（HTML 模板、chromium headless 截图、Guix 字体、HTML 实体双重转义）见 `hermes-cron-ops` 的 `references/image-report-rendering.md`，此处不重复。
- 渲染命令见 `SKILL.md` 四步流程。`--top` 在 `digest_build` 与 `digest_render` 两边必须同值：两边按同一算法（picked 顺序 + URL 去重）各自计算图片编号，不一致就图文错位。prompt 里把同一个数写死。
- 渲染成品写 `~/.cache/twitter-digest-render/`（`digest_render.py` 的 `emit()` 与 `fontconfig_for_serif()` 均指向该目录，fontconfig cache 同迁 `~/.cache/fontconfig-serif`）。本机 `/tmp` 虽是持久 Btrfs 子卷，Guix 的 `cleanup-/tmp` root-one-shot-service 每次开机都 `find /tmp -mindepth 1 -delete`（用 `/run/cleanup-tmp-done` 保证单次开机只清一次）；成品、`fonts-serif.conf`、fontconfig cache 放 `/tmp` 会在开机时消失，投递 job 拿不到文件。改输出路径时同步 cron prompt 里的 `daily.md` 路径、`MEDIA:` 行与 notepad 路径，改完必须 `hermes cron edit <id> --prompt "$(cat <prompt 源>)"`（job 存内联快照）。`MEDIA:` 与 notepad 必须写字面绝对路径，`$HOME` 不经 shell 展开。
- **`--top` / 图片编号**：同上；渲染器重算编号与 digest_build 导出编号必须一致。
- **成品长图必须逐段 vision 验收后才发**：竖长图动辄 7000+ px，整图丢给 vision 会被降采样，小字和图内截图全糊。用 PIL 切成 2~3 段（每段 ≤2400 px 高）分别检查：文字截断/溢出、分组标题、`![imgN]` 是否嵌对位置、有无缺字形方块。验收通过才发 `MEDIA:`。
- **配图正常写**：渲染器以 contain 限高完整显示（横图 max-height 760px、方图 520px、竖长图 560px），表格表头、列名、坐标轴不会被裁。日报按素材正常写 `![imgN]`（一条最多 2 张，放在来源之前），**不得以「裁切不安全」为由弃图**。唯一无图的情形是 `fetch_image` 下载失败（pbs.twimg.com 不可达时静默变无图卡片），验收时看图位有无图即可。

## 卡片式排版

每条正文独立卡片：ivory 填充从暖纸底浮起、无闭合描边、6px 圆角。自上而下依次为：`cnum` 序号（17px 灰小标签，**不要**用右上角绝对定位的大数字——长文案会逼文字让位，且低透明度下几乎看不见）→ `ctitle` 标题（serif 23px，来自 md 的 `###` 行）→ `cledeg` 一句话结论框（浅底 + 左侧 accent 竖线，来自 `>` 行）→ 多个 `p.item` 正文段 → `figure.fig` 证据图 → `csrc` 来源行（14px、word-break:break-all）。分组标题右侧的 `N 条` 计数与页头总条数由渲染器自动生成，不要写进 md。

## 验收 pitfalls

- **对照参考样本时先确认样本完整**：聊天预览的长图只显示前几屏，据局部统计「展开了 N 条」会得出相反的结论（把全量展开误判成严格取舍）。看总条数、分组计数与末条编号是否连续到底。分段送 vision 若 2400px 仍 request timed out，缩到 55%~72% 另存 JPEG 再送，文字仍可辨，别原样重试。
- **vision 验收报的疑似文字错误先核对 HTML 再改**：`digest_render.py` 落在 `~/.cache/twitter-digest-render/digest-md-D.html` 的是渲染前完整文本，grep 它即可判定是渲染问题还是 vision 对小字的 OCR 误读（实测 `lsposed` 被读成 `isposed`、相邻小字漏笔画）。别凭 vision 输出直接改日报。
- **改 `digest_render.py` 的解析或卡片结构后先跑结构回归**：`python3 ~/.local/share/hermes/skills/devops/twitter-digest-pipeline/scripts/test_render_struct.py`。断言 `###` 卡片（标题/结论框/来源行/多段正文）的解析与 HTML 输出、裸文本格式兼容、要闻组混入卡片时的降级。渲染器解析失败不报错、只静默变形（粗体行整组消失是先例），结构改动必须用断言锁住。
