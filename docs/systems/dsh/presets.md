# DSH Presets 与 dsh-TUI

## 自定义 Agent Presets

**`.agent-presets/` 目录发现机制不存在**（`dsh-agent-presets` 包已移除），shipped 四档由 `dsh-web-app` 包的 `presets/*.patch.yml` 以行声明注册。用户 preset 一律在 `profiles/web/cordis.patch.yml` 里以 `- insert:` 块声明一行 `@deepseek-ai/dsh-agent-preset`：

```yaml
- insert:
    - id: preset-minimal-guix # 行 id（patch 内寻址用）
      name: "@deepseek-ai/dsh-agent-preset"
      config:
        id: minimal-guix # preset id（会话引用、registry 去重键）
        name: 极简模式（Guix） # 显示名
        description: ... # 选择器里的一行说明
        order: 3.5 # 官方四档 standard=1 ptc=2 minimal=3 cordis=4
        plugins: [...组合行列表...] # 即旧 agent.cordis.yml 的内容
```

- **顶层 `- id:` 是覆盖语义**（按 id 定位已有行改 config），注册新行必须走 `- insert:` 块——写成顶层行会报 `patch: entry "..." not found` 且被静默跳过。
- **registry 按 `config.id` 去重**（重复即抛 `Duplicate agent preset`），官方四档先注册，同 id 的自定义块会直接报错——想改内置 `minimal` 只能换 id 另立副本（`minimal-guix` 即由此而来）。
- **相对路径行按 profile 目录解析**：`preset-plugins/xxx.mjs` 的行名写 `./preset-plugins/xxx.mjs`（Loader 的 baseUrl 锚定在 profile 目录）。组合内的 `!!js` 表达式照常可用。
- **验证**：`dsh --profile web --dump-config 2>&1 | grep '^- id: preset-'` 应列出七行（官方四档 + 自定义三档）。`--dump-config` 不 mount，实际挂载错误（如 .mjs 解析失败）在 boot 时以 `agent preset <id>: <原因>` warn 进 `~/.local/state/dsh/web.log`，选择器里该档带 `broken` 标注。
- **升级重同步**：diff 官方 `<dsh-web-app>/presets/*.patch.yml`，把差异套回 patch 里的 preset 块，重点保住 `terminal-bash` 行的 `shellPath`（Guix 无 `/bin/bash`，见 [troubleshooting.md](troubleshooting.md) 第 2 条）。
- 默认 preset 的选择持久化在 settings（`agent-presets` 命名空间，UI 的 General 设置页写入）；`$DSH_HOME/settings.yaml.imported` 是 0.1.7 首启从旧全局 settings.yaml 导入后的改名备份，仅作参考，不参与运行。

当前三档：

| preset id      | order | 说明                                                                                                               |
| -------------- | ----- | ------------------------------------------------------------------------------------------------------------------ |
| `minimal-guix` | 3.5   | 内置 minimal 副本 + `shellPath` 适配 Guix（无 `/bin/bash`）                                                        |
| `simple-mode`  | 3.6   | minimal-guix 工具面 + 完整上下文注入（AGENTS.md / 技能目录 / 系统提示词 / agenote）                                |
| `liangshen`    | 5     | 首轮 Minimal 双工具锚定，首工具调用后开放完整目录，压缩后重新锚定（V4 轨迹评估用，6 个 .mjs 在 `preset-plugins/`） |

## dsh-TUI Profile

dsh-TUI（上游 `ccch1mneyyy/dsh-TUI`，npm `@deepseek-harness-tui/dsh-tui`）是官方收录的 TUI 补位插件：鲸鱼顶栏 / 实时状态 / 流式思考 / 双击 Esc 回滚 / 上下文进度 + TPS。它与 web profile **平级但独立**——插件自带 agent preset，与 web 的三套自定义 preset、chrome App 窗口那条链路互不干扰。不并进 web profile 是刻意的：并进去会把 TUI 的 preset 行注册进 web 的组合，而两边预设、shell 方言与渲染方式都不同。

- **形态**：独立 profile `profiles/dsh-tui/`，随上游一键脚本 `install.sh`（`dsh plugin --profile dsh-tui add`）的建法，故沿用官方形态。入口 `dsh tui` 直 exec profile 内的完整 launcher 副本，不引上游 `dsh-tui`/`dst` 两个 bin 到 `~/.local/bin`。
- **数据目录**：上游把数据目录硬编码为 `join(homedir(), '.dsh-tui')`（`lib/types/utils/paths.js` 的 `DATA_DIR` + bin/launcher 与十余个 prefs 模块的内联构造），**无环境变量口子**，改 HOME 或打补丁都会被 `dsh update` 冲掉。故用 `~/.dsh-tui` → `$DSH_HOME/dsh-tui/data/` 的软链回填，上游无感知。`dsh update` 会回源 launcher 但不会动 `$DSH_HOME` 下的用户数据，此形态可持久；若上游未来提供 dataDir 配置再评估。
- **compat 门同样生效，豁免文件按版本线增删**：`compatibility.json` 是**版本豁免授权表**（精确 `pkg@version` → 精确 DSH 运行时版本列表），不是「TUI 能不能加载」的总开关——读不到文件即「无豁免」，插件仍按自己的 peer 范围正常判定。真要让 TUI 消失，得让它的 peer 范围与本体对不上，而不是删授权文件。判定：`dsh --profile dsh-tui --dump-config | grep -c '^- id:'`（当前 119 条），或 `dsh tui doctor` 输出的 `config: .../cordis.patch.yml` 行。**注意**：删掉该文件不会让 TUI 消失（实测移走后 dump-config 条目数不变）。授权用上游命令写：`dsh plugin --profile dsh-tui allow-version '@deepseek-harness-tui/dsh-tui@<ver>' --dsh-version <dshver> --accept-risk`（写的是部署侧实体文件，须回灌仓库源，见 [dsh/AGENTS.md](../../../dotfiles/mutable/agents/dsh/AGENTS.md) 的 stow 忽略规则）。
- **版本线**：TUI 0.18.0 + 本体 0.2.2-rc.1，`compatibility.json` 按此线写 `{"@deepseek-harness-tui/dsh-tui@0.18.0": ["0.2.2-rc.1"]}`。上游再发新版时用授权命令同步两处：`dsh plugin --profile dsh-tui allow-version '<pkg>@<ver>' --dsh-version <dshver> --accept-risk`（写的是部署侧实体文件，须回灌仓库源）。
- **`tool-ralph` 的 patch 告警是上游的，不是本包的**：TUI bundle 自带的 `cordis.patch.yml` 有一行 `- id: tool-ralph / disabled: true`，而本体的 base 层已不再注册该 host 行，于是每次 boot 报 `[@deepseek-harness-tui/dsh-tui] patch: entry "tool-ralph" not found`。上游同款行在 `tool-str-replace-editor` 上专门写了注释解释同类现象。纯告警，不影响任何功能，**不要在本包侧找 bug**。
- **profile 层 patch 无法给 preset 行打补丁**：目标 id 要等 preset 挂载后才存在，提前写只会每次 boot 报 `patch: entry "terminal-bash" not found`。`shellPath` 坑只在切到 `minimal`/`liangshen` 时需要按 web 侧手法补；默认 `standard` preset 挂 `tool-bash`（subprocess 非 PTY），不吃这个坑。
