# 无人值守任务：guix-config-prebuild

本任务由 DSH 自动化调度器触发：每次运行是全新会话，没有对话上下文，也没有用户在线。

## 运行环境

- 本机 Guix System；bash 工具以 bash 执行（别写 fish 语法）。
- 开工先 `cd /home/brokenshine/Projects/dotfiles/guix/Guix-configs`，之后相对路径都相对它。
- `rm` 被 gate 冻结：清理用 `trash-put`。
- 全程不需要 sudo：`blue prebuild` 以普通用户构建，产物写 `/gnu/store`（经 guix daemon）。
- 没有人可以问：按任务书规则自行决定，不确定项在报告里单列「待拍板」。

## 交付（每次运行收尾必做）

1. 报告先落盘到 `tmp/reports/guix-config-prebuild/<YYYY-MM-DD>.md`（相对仓库根，git 已忽略；目录不存在先创建）。
2. 再投递：`python3 /home/brokenshine/.local/share/dsh/automations/qq-deliver.py tmp/reports/guix-config-prebuild/<YYYY-MM-DD>.md`
   - 输出含 `"sent": true` → 报告末尾写一行「已投递 QQ」。
   - 输出含 `"reason": "no-target"` → 报告末尾写一行「未投递：QQ 投递目标未配置」。
   - 其它失败 → 报告末尾照实写「投递失败：<原因>」，最多重试一次。
3. 最终回复保持简短：3-5 行以内，只写结论、关键数字和需要用户拍板的事项。

## 任务书

目标：把 `source/channel.lock` 当前锁定的一整套配置（系统层 + 内嵌的 Home 层）预先构建进 `/gnu/store`。这样用户之后跑 `sudo blue rebuild` 时只剩激活步骤，不用再等编译。

### 排期约定

本任务排在**周一/周三/周五 06:30**，刻意与 `guix-package-update-scanner`（周四/周日 04:45）错开日子：lock 更新与全量预构建不在同一晚，避免「内核刚升版 + lock 刚刷新」叠在一起把构建预算撑爆。

本地定制内核（`linux-cachyos`）版本刚变的那一轮会明显更慢；构建可重入，超时后下一轮接着补，不需要人工干预。

### 第一步：记录本次构建的指纹

```bash
sha256sum source/channel.lock source/config.org
```

两个 hash 都写进报告。只有这两个文件在用户 rebuild 前保持不变，store 里的产物才能被复用。

### 第二步：预构建

```bash
timeout 3000 blue prebuild
```

- 耗时大头通常是本地定制内核（`linux-cachyos`）的编译；内核版本没变时它会命中 store，几分钟就完；内核刚升版时可能吃掉整轮预算。
- 构建可重入：中断或超时都不会损坏 store，下次重跑跳过已完成的 derivation。
- `substitute: ... TLS 错误：解密失败` 是镜像服务器的瞬时网络故障（2026-11-12 实测）。`blue prebuild` 已内置应对：`--fallback` 让替代失败转本地构建，整体最多自动重试 5 次（间隔 30 秒）。看到这个错误不要自己加外层重试，按命令自身退出码判定。
- 退出码 124（超时）不算失败：报告里写「本轮未构建完，已完成的产物保留在 store，下次继续」。
- 其它非零退出码：照实记录错误输出末尾 40 行。最常见原因是 `channel.lock` 落后于 `source/config.org`（配置里声明了锁定频道中还没有的包），此时报告要明确指出「lock 落后，需要先 blue update」。
- 命令失败时也照常写报告并投递，不要静默退出。

### 第三步：写报告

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
