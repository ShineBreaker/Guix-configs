# 无人值守任务：guix-config-prebuild

本任务由 DSH 自动化调度器触发：每次运行是全新会话，没有对话上下文，也没有用户在线。

## 运行环境

- 本机 Guix System；bash 工具以 bash 执行（别写 fish 语法）。
- 开工先 `cd /home/brokenshine/Projects/dotfiles/guix/Guix-configs`，之后相对路径都相对它。
- `rm` 被 gate 冻结：清理用 `trash-put`。
- 全程不需要 sudo：`blue prebuild` 以普通用户构建，产物写 `/gnu/store`（经 guix daemon）。
- 没有人可以问：按任务书规则自行决定，不确定项在报告里单列「待拍板」。

## 交付（每次运行收尾必做）

1. 报告先落盘到 `.automation-state/reports/guix-config-prebuild/<YYYY-MM-DD>.md`（相对仓库根，git 已忽略；目录不存在先创建）。
2. 投递：调用 `dsh_im_send_report` 工具（`botId=qq_22a2f1c6ed31326c0db05084`、`targetId=tgt_7fac8f78eeeae510`、`path=.automation-state/reports/guix-config-prebuild/<YYYY-MM-DD>.md`）。返回 `sent=true` 即成功；报告末尾如实写投递结果。
   - 该工具不存在时回退：`python3 /home/brokenshine/.local/share/dsh/automations/qq-deliver.py .automation-state/reports/guix-config-prebuild/<YYYY-MM-DD>.md`
   - 输出含 `"sent": true` → 报告末尾写一行「已投递 QQ」。
   - 输出含 `"reason": "no-target"` → 报告末尾写一行「未投递：QQ 投递目标未配置」。
   - 其它失败 → 报告末尾照实写「投递失败：<原因>」，最多重试一次。
3. 最终回复保持简短：3-5 行以内，只写结论、关键数字和需要用户拍板的事项。

## 任务书

目标：把 `source/channel.lock` 当前锁定的一整套配置（系统层 + 内嵌的 Home 层）预先构建进 `/gnu/store`。这样用户之后跑 `sudo blue rebuild` 时只剩激活步骤，不用再等编译。

### 排期约定

- 内核跟踪（`cachyos-kernel-tracker`）：**每周一 03:50**，任务书内另有 10 天最小升级间隔，实际每 1-2 周才升一次。
- 系统 lock 更新（`guix-package-update-scanner`）：周四/周日 04:45。
- 本任务：**每天 06:30**，但用指纹短路——配置没变就几秒退出，变了才真构建。

这样内核变更日（周一）与 lock 变更日（周四/周日）天然错开，每次预构建最多消化一种变更，不会出现「内核刚升版 + lock 刚刷新」叠在一起。

### 第零步：变更检测（先做，避免每天空跑）

```bash
STATE_DIR=.automation-state/guix-config-prebuild
FP=$(sha256sum source/channel.lock source/config.org | sha256sum | cut -d' ' -f1)
LAST=$(cat "$STATE_DIR/fingerprint" 2>/dev/null || true)
echo "当前指纹 $FP / 上次 ${LAST:-无}"
```

**状态目录不能放 `tmp/`**：`blue rebuild` / `blue home` 成功后 `apply-config` 会 `delete-file-recursively` 整个 `tmp/`，状态会跟着没。`.automation-state/` 在仓库根、已被 gitignore，rebuild 不碰。

- 与 `LAST` 相同 → 报告写一行「配置未变（$FP），无需预构建」，**不投递 QQ**，直接结束。
- 不同或首次 → 继续下一步；`blue prebuild` 退出码 0 之后写指纹：

```bash
mkdir -p "$STATE_DIR" && echo "$FP" > "$STATE_DIR/fingerprint"
```

只有构建成功才写指纹；超时（124）或失败一律不写，下一轮接着补。

两个文件各自的 sha256 也写进报告。只有它们在用户 rebuild 前保持不变，store 里的产物才能被复用。

### 第一步：预构建

```bash
timeout 3000 blue prebuild
```

- 耗时大头通常是本地定制内核（`linux-cachyos`）的编译；内核版本没变时它会命中 store，几分钟就完；内核刚升版时可能吃掉整轮预算。
- 构建可重入：中断或超时都不会损坏 store，下次重跑跳过已完成的 derivation。
- `substitute: ... TLS 错误：解密失败` 是镜像服务器的瞬时网络故障（2026-11-12 实测）。`blue prebuild` 已内置应对：`--fallback` 让替代失败转本地构建，整体最多自动重试 5 次（间隔 30 秒）。看到这个错误不要自己加外层重试，按命令自身退出码判定。
- 退出码 124（超时）不算失败：报告里写「本轮未构建完，已完成的产物保留在 store，下次继续」。
- 其它非零退出码：照实记录错误输出末尾 40 行。最常见原因是 `channel.lock` 落后于 `source/config.org`（配置里声明了锁定频道中还没有的包），此时报告要明确指出「lock 落后，需要先 blue update」。
- 命令失败时也照常写报告并投递，不要静默退出。

### 第二步：写报告

报告至少包含：

- `source/channel.lock` 与 `source/config.org` 的 sha256
- 构建结果：完成 / 超时 / 失败
- 耗时（分钟）
- 本轮实际要构建的派生（从 `blue prebuild` 输出里摘「将构建以下派生」段落；没有该段落说明全部命中缓存）
- **耗时归因**：把构建的派生分成三类列出——
  1. 本地定制内核（`linux-cachyos*` 及其模块）：真正编译，几十 W钟，属正常；
  2. `-bin` 类预编译包（名字含 `-bin`，构建期只解包 + patchelf）：几分钟内，属正常；
  3. 其余需要真正编译的包：这是异常信号。
- **异常判据**（命中任一条就在报告里单列「异常」）：
  - 本轮构建了 `linux-cachyos`，但它的版本与当前运行内核（`readlink -f /run/current-system/kernel` 对应 profile 下的 `lib/modules/`）**相同**——说明内核没变却重编了；
  - 出现第 3 类包（非本地内核、非 `-bin` 的实编译），说明 substitute 覆盖不足，weather 口径与实际 closure 不一致，需要人工检查。
- 一句操作提示：**直接 `sudo blue rebuild`；rebuild 前不要跑 `blue update`，否则 lock 变了预构建作废**

## 硬性约束

- 不要运行 `blue rebuild`、`blue home`、`guix system reconfigure`（需 sudo / 会改系统，AI 禁跑）。
- 不要运行 `blue update`（更新 lock 是 guix-package-update-scanner 的职责，本任务只按当前 lock 构建）。
- 不要运行 `guix gc`（会删掉刚构建的产物）。
- 不要编辑 `source/config.org`、`source/channel.lock`、`blueprint.scm`。
- 不要在报告或回复里贴完整构建日志，只摘关键段落。
