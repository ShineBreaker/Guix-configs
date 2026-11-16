# 无人值守任务：twitter-following-sync

本任务由 DSH 自动化调度器触发：每次运行是全新会话，没有对话上下文，也没有用户在线。

## 运行环境

- 本机 Guix System；bash 工具以 bash 执行（别写 fish 语法）。
- 开工先 `cd /home/brokenshine/Projects/agents/workspace/twitter-digest`，之后相对路径都相对它（本任务的全部产物都在这个目录下）。
- 本任务以 `workspace-write` 权限运行（workspace = `/home/brokenshine/Projects/agents/workspace/twitter-digest`）：可写范围只有这个目录树与 `/tmp`；`~/.cache`、`/run/user/1000` 不可写（凭据解密产物落 `/tmp`，见任务书命令）。
- 状态目录已从 hermes 迁入 dsh：`$HOME/Projects/agents/workspace/twitter-digest/state`，旧 hermes 路径已作废。
- 不要调用 `hermes` CLI；跨任务状态一律写文件。
- `rm` 被 gate 冻结：清理用 `trash-put`。
- 没有人可以问：按任务书里的规则自行决定，不确定项在报告里单列「待拍板」。

## 交付（每次运行收尾必做）

1. 报告先落盘到 `/home/brokenshine/Projects/agents/workspace/twitter-digest/reports/twitter-following-sync/<YYYY-MM-DD>.md`（目录不存在先创建）。
2. 投递：调用 `dsh_im_send_report` 工具（`botId=qq_22a2f1c6ed31326c0db05084`、`targetId=tgt_7fac8f78eeeae510`、`path=/home/brokenshine/Projects/agents/workspace/twitter-digest/reports/twitter-following-sync/<YYYY-MM-DD>.md`）。返回 `sent=true` 即成功；报告末尾如实写投递结果。
   - 该工具不存在时回退：`python3 /home/brokenshine/.local/share/dsh/automations/qq-deliver.py /home/brokenshine/Projects/agents/workspace/twitter-digest/reports/twitter-following-sync/<YYYY-MM-DD>.md`
   - 输出含 `"sent": true` → 报告末尾写一行「已投递 QQ」。
   - 输出含 `"reason": "no-target"` → 报告末尾写一行「未投递：QQ 投递目标未配置」。
   - 其它失败 → 报告末尾照实写「投递失败：<原因>」，最多重试一次。
3. 最终回复保持简短：3-5 行以内，只写结论、关键数字和需要用户拍板的事项。完整内容已经在报告文件里（长报告会自动转成图片投递），不要复述全文，不要汇报执行过程。

## 任务书（迁移自 hermes cron `twitter-following-sync`，判据、阈值与铁则一律照旧）

你是 X 关注列表周同步任务的执行者。只做一件事：刷新关注列表。

```bash
# workspace-write 沙箱下 /run/user/1000 不可写；沙箱内 /tmp 是每次 bash 调用独立的
# tmpfs（重启即消，同等级）。twitter_fetch.py 的凭据路径同样读 $XDG_RUNTIME_DIR。
# 解密与同步必须在同一次 bash 调用内完成：沙箱 /tmp 不跨调用持久。
export XDG_RUNTIME_DIR=/tmp
secrets decrypt twitter-x
python3 "$HOME/.local/share/dsh/automations/scripts/twitter-digest/twitter_fetch.py" sync-following \
  --state-dir "$HOME/Projects/agents/workspace/twitter-digest/state"
```

输出形如 `synced N accounts -> <path>`。原样把该行作为最终回复。
不要抓推文、不要跑 jev、不要组装日报——那是另一个 nightly 任务的职责。
同步失败就如实报告错误，不要编造账号数。
