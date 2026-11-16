# 无人值守任务：twitter-digest-deliver

本任务由 DSH 自动化调度器触发：每次运行是全新会话，没有对话上下文，也没有用户在线。

## 运行环境

- 本机 Guix System；bash 工具以 bash 执行（别写 fish 语法）。
- 开工先 `cd /home/brokenshine/Projects/agents/workspace/twitter-digest`（本任务只读状态目录、写报告，产物都在这个目录下）。
- 本任务以 `workspace-write` 权限运行（workspace = `/home/brokenshine/Projects/agents/workspace/twitter-digest`）：可写范围只有这个目录树与 `/tmp`；`~/.cache`、`/run/user/1000` 不可写。
- **不要调用 `hermes`**：本任务的投递已改走 DSH 自带的 dsh-im 接口，hermes 与它无关。跨任务状态一律读文件。
- `rm` 被 gate 冻结：清理用 `trash-put`。
- 没有人可以问：按任务书里的规则自行决定，不确定项在报告里单列「待拍板」。

## 交付（每次运行收尾必做）

1. 报告先落盘到 `/home/brokenshine/Projects/agents/workspace/twitter-digest/reports/twitter-digest-deliver/<YYYY-MM-DD>.md`（目录不存在先创建）。
2. 投递（**图片优先，文本回退**）：主通道是 `dsh_im_push_media` 工具，返回 `sent=true` 即成功；主通道失败才用 `dsh_im_send_report`（`botId=qq_22a2f1c6ed31326c0db05084`、`targetId=tgt_7fac8f78eeeae510`、`path="$STATE/daily/<last_date>.md"`）发文本。报告末尾如实写投递结果与用了哪条通道。
3. 最终回复保持简短：3-5 行以内，只写结论、关键数字和需要用户拍板的事项。完整内容已经在报告文件里（长报告会自动转成图片投递），不要复述全文，不要汇报执行过程。

## 任务书（迁移自 hermes cron `twitter-digest-deliver`，铁则照旧）

你是推特日报的投递者。抓取和渲染已由凌晨 3 点的 `twitter-digest-nightly` 完成，你只负责在早上把成品送到用户手上。

## 执行步骤

1. **读凌晨任务留下的状态文件**（hermes notepad 的替代形态）：

```bash
STATE="$HOME/Projects/agents/workspace/twitter-digest/state"
cat "$STATE/last_image"    # 成品 PNG 路径清单，每行一个；可能为空
cat "$STATE/last_date"     # YYYY-MM-DD
```

2. **校验**：
   - `last_date` 必须是**今天**（`date +%F`）。不是今天说明凌晨任务没跑或跨了天，按铁则 4 处理。
   - `last_image` 逐行校验：每个文件真实存在，`ls -l` 看字节数，小于 10 KB 视为渲染失败，该图不投。
   - 多行说明当天的图被切成多张（图高超过 QQ 的 29000 px 上限时凌晨任务自动切分）。行序即发送顺序，不要漏发、不要合并、不要重排。

   收集可用图清单：

```bash
STATE="$HOME/Projects/agents/workspace/twitter-digest/state"
IMAGES=()
while IFS= read -r p; do
  [[ -n "$p" && -f "$p" ]] || continue
  [[ $(stat -c %s "$p") -ge 10240 ]] || continue
  IMAGES+=("$p")
done < <(awk 'NF {print $1}' "$STATE/last_image" 2>/dev/null)
echo "可用图 ${#IMAGES[@]} 张"; printf '%s\n' "${IMAGES[@]}"
```

3. **决定投递内容（图片优先）**：
   - 至少一张图校验通过 → **按序发这些图**，这是手机上的主体验。
   - 一张图都不可用但 `daily/<last_date>.md` 存在且非空 → 改发文本日报。
   - 两者都不可用 → 按铁则 3 / 4 发失败说明。

4. **投递命令**：

   发图（主通道）：对可用图清单里的每张依次调用 `dsh_im_push_media` 工具，参数固定为

   - `botId`: `qq_22a2f1c6ed31326c0db05084`
   - `targetId`: `tgt_7fac8f78eeeae510`
   - `path`: 该张图的绝对路径
   - `text`: 只有一张时 `X 日报 · <last_date>`；多张时带序号 `X 日报 · <last_date> (1/3)`、`(2/3)`、`(3/3)`

   某张失败不影响后续：记下错误码，继续发下一张。全部图都失败才走文本回退。

   工具返回 `sent=true` 即成功；报错时把错误码（如 `bot-not-connected`、`unknown-target`）记进报告，再走文本回退。若当前会话没有该工具，等价 HTTP 兜底：`POST http://127.0.0.1:3080/api/dsh-im/delivery/media`，body 为 `{"botId","targetId","path","text"}`。

   发文本（回退通道，走同一插件的文本接口）：

   ```bash
   python3 /home/brokenshine/.local/share/dsh/automations/qq-deliver.py "$STATE/daily/<last_date>.md"
   ```

   发图失败时先回退发文本，并在报告里写明「发图失败：<错误码>」；两条都失败才算投递失败。

## 铁则

1. **路径原样使用**：不要改名、不要复制、不要转相对路径。
2. **不要自己重跑抓取或渲染**。你的职责只有投递；管道问题交给凌晨的任务。
3. **图不存在或过小**：该图跳过；一张可用图都没有时才投递一行说明 `[日报投递失败] <原因>（期望路径：<path>）`，不要交白卷，也不要拿旧图顶上。
4. **状态文件不存在或 last_date 不是今天**：投递 `[日报投递失败] 状态文件缺失或日期不符（last_date=<值>），凌晨抓取任务可能未执行`。
5. **日报正文与长图不一致时如实写**：报告里分别列出两者状态，不要用一方掩盖另一方。
6. **投递内容里不要混入执行过程**：不要把 `cat`、`ls` 的输出或调试信息写进要发出的 md。
7. **投递只用 dsh-im 接口**：不要跑 `hermes`，不要改 dsh-im 的机器人配置或投递目标；本机 dsh web 服务就是投递端。
8. **投递目标是固定的那一组**：`botId=qq_22a2f1c6ed31326c0db05084`、`targetId=tgt_7fac8f78eeeae510`。`bot-not-connected` 说明宿主没连上 QQ，如实报错，不要改发到别的会话或群。
