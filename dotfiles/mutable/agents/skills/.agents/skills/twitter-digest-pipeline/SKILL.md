---
name: twitter-digest-pipeline
description: "X（推特）日报管道：抓取、jev 判分、中文日报组装、竖长图渲染到 QQ 投递。触发：日报没收到或投递失败 / 长图缺字、截断或图注错位 / 调 jev 阈值或增改信息源 / 抓取与渲染问题 / 改 cron 任务或 notepad——任一出现即调用。"
---

# X（推特）日报管道

每日从关注账号抓推文 → jev 价值判定 → 组装中文日报 markdown → 渲染成一张竖长图投递到 QQ。

## 路由

| 任务 | 读 |
| --- | --- |
| 信息源、抓取端点、子命令与登录态 | `references/fetch-sources.md` |
| jev 阈值设计与判分验证 | `references/jev-thresholds.md`、`references/jev-calibration.md` |
| 加工规则、卡片格式、取材、质量诊断 | `references/digest-content.md` |
| 渲染、排版、vision 验收、结构回归 | `references/rendering.md` |
| cron 任务、notepad、投递与运维 | `references/ops.md` |

## 位置

- 脚本：`$HERMES_HOME/scripts/twitter-digest/`（dotfiles 源在 Guix-configs `dotfiles/mutable/agents/hermes/.local/share/hermes/scripts/twitter-digest/`，stow 直链，改源即生效）
- 状态：`$HERMES_HOME/state/twitter-digest/{new,scored,picked,raw,trends,errors}/`
  - `trends/YYYY-MM-DD.json` 是 `explore` 子命令产出的趋势与 Today's News 标题，不是推文，喂不进 jev
- cron prompt 源：`dotfiles/mutable/agents/hermes/.local/share/hermes/cron-prompts/twitter-digest.md`（抓取）、`cron-prompts/twitter-digest-deliver.md`（投递）
- cron job：`twitter-digest-nightly`（每天 03:00，抓取 + 判分 + 加工 + 渲染，`--deliver local`）与 `twitter-digest-deliver`（每天 08:00，`--deliver qqbot`）。细节见 `references/ops.md`。

## 四步流程

```bash
python3 $HERMES_HOME/scripts/twitter-digest/twitter_fetch.py fetch \
  --state-dir $HERMES_HOME/state/twitter-digest --since-days 2 --count 20 --logged-in --resume --interval 2
python3 $HERMES_HOME/scripts/twitter-digest/jev_score.py score \
  --input $HERMES_HOME/state/twitter-digest/new/<date>.json --state-dir $HERMES_HOME/state/twitter-digest
python3 $HERMES_HOME/scripts/twitter-digest/digest_build.py build \
  --state-dir $HERMES_HOME/state/twitter-digest --top N
python3 $HERMES_HOME/scripts/twitter-digest/digest_render.py md daily.md \
  --variant D --title 日报 --state-dir $HERMES_HOME/state/twitter-digest --date <date> --top N --out <png>
```

- 抓取分批断点续跑（`--resume`）：progress 里已完成的账号会被跳过，想全量重抓先清断点文件。
- **`--top` 在 `digest_build` 与 `digest_render` 两边必须同值**（否则图文编号错位，见 `references/rendering.md`）。
- **成品长图必须逐段 vision 验收后才发**（验收方法见 `references/rendering.md`）。
- **临时预览不要污染 notepad**（见 `references/ops.md`）。
- 改 prompt 源后必须 `hermes cron edit <id> --prompt "$(cat <prompt 源>)"` 才生效；脚本入口改动时 prompt 源与已提交的 cron 任务一起改。
