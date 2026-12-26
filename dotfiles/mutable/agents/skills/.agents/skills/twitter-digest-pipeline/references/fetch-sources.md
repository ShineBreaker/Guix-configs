# 抓取与信息源

## 子命令

| 子命令 | 端点 | 特点 |
|---|---|---|
| `fetch` | UserTweets（逐账号） | 224 账号分批 + 断点续跑；慢但可恢复 |
| `feed --source for-you` | HomeTimeline | 一次拿整条推荐流，**含非关注账号**；只有一页，不能续跑 |
| `feed --source following` | HomeLatestTimeline | 关注账号最新推文，一次拿全；与 fetch 高度重叠 |
| `explore` | ExplorePage | 趋势 + AI 生成的 Today's News + 高热推文；趋势单独存 `trends/` |

```bash
python3 $HERMES_HOME/scripts/twitter-digest/twitter_fetch.py feed \
  --state-dir $HERMES_HOME/state/twitter-digest --source for-you --count 40
python3 $HERMES_HOME/scripts/twitter-digest/twitter_fetch.py explore \
  --state-dir $HERMES_HOME/state/twitter-digest
```

- 除 `fetch`（guest 只能拿精选面板）外都**必须登录态**：先 `secrets decrypt twitter-x`。
- 推荐流实测：约 48 条抓取中约三分之一来自非关注账号，jev 过筛约 21 条——关注列表外的 AI 工具/生态内容主要靠它补。
- queryId 会随 X 发版失效（404 且 body 为空）。更新办法见 `web-data-harvesting` skill 的 `references/webpack-chunk-manifest.md`。
- **抓取用 `feed --source following` 一次拿全**：单次约 99 条、覆盖全部活跃账号。不要用逐账号 224 × 2s 分批跑——每天只覆盖 11 到 14 个账号（9 天才一轮）。
- **`promoted-` 前缀的 entry 是广告**，与普通推文同为 `TimelineTweet`，只能靠 entryId 挡；`test_feed_parse.py` 里有对应断言。

## 信息源清单（当前 `fetch` 只用了第 1 个）

qid 会随 X 发版失效；失效时按 `web-data-harvesting` 的 `references/webpack-chunk-manifest.md` 重挖。

| 源 | 端点 | 登录态 | 实测规模 |
| --- | --- | --- | --- |
| 关注账号时间线 | `UserTweets` `jeAA-59Y9FL7FmjgBNIVPw` | 必须 | 每账号 ~20 条，224 账号分批 |
| For You 个性化推荐 | `HomeTimeline` `og4a4SdSF3WiQkkwaPCdPg` | 必须 | 单次 ~38 条，多数来自非关注账号 |
| Following 时间线 | `HomeLatestTimeline` `OQPHTgwczzp9RMAPt6BH9A` | 必须 | 单次 ~113 条，与 UserTweets 高度重叠但一次拿全 |
| 趋势 + Today's News | `ExplorePage` `7JBlImZfRkZIptknshoqCA` | 必须 | 30 条趋势 + AI 新闻标题 + 高热推文 |
| 趋势（轻量） | `1.1/trends/place.json?id=<woeid>` | guest 可 | 全球 1 / 美国 23424977 / 日本 23424856 |

- **推荐流条目带 `injectionType`**（`ForYouPhoenixRetrieval` / `ForYouSimclusters` / `ForYouInNetwork`），这是区分「算法推荐」与「关注网络」的唯一字段；按它过滤或标注，别把两类混成同一条。
- HomeTimeline / HomeLatestTimeline 响应与 `UserTweets` 结构兼容（`legacy.full_text` / `favorite_count` / `extended_entities.media` / `core.user_results`），`_extract_media()` 可直接复用；推荐流多一个 `views` 字段，现有 state 未存。
- **`ExplorePage` 的 Today's News 是 `is_ai_trend` 的 `TimelineTrend`，不是推文**：没有 `full_text` 和媒体，不能直接当日报条目，只能当要闻线索。要展开成正文需 `SearchTimeline`，该端点已 404。
- **guest 态 `UserTweets` 只返回账号精选/pinned 面板**（高赞老帖、约 98 条封顶），不是最新时间线。缺 cookie 时日报会静默变成老内容——显式报「凭据缺失，跳过本次」，不要退 guest 糊盖。
- **ExplorePage 的 `SearchTimeline` 打不通**（404，X 已挪端点）：趋势名拿得到，但「点进趋势看推文」这条链断了。趋势只能当要闻线索，正文仍靠 feed/explore 的推文。
- **ExplorePage 的 `trending` 段返回空**（`GenericTimelineById` 对 trending/news/sports 的 timelineId 全返回 0 entries 或 Internal server error），只有 `initialTimeline` 的 for_you 段有数据。别在这上面浪费时间。
- **`CombinedLists` 需要 viewer userId**（422 `variable "userId" must be defined`），本账号实测无 list，未继续挖 ListLatestTweetsTimeline。

## 预览 / 试跑一条扩充后的日报

用户临时要看某天效果时，不必等 cron：手动跑 `digest_build --top N` 拿素材 → 写中文日报 markdown → `digest_render.py` 出图 → 直接以 `MEDIA:<png>` 作为最终回复（走 QQ 投递）。
注意别把 notepad 的 `last_image` 指向这张预览图，否则次日 08:00 的投递 job 会重发它。
