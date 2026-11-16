# agents/dsh — DeepSeek Harness 配置与部署

本包是 DeepSeek Harness（DSH，一切皆插件的 Agent Harness 框架）的 Guix 部署包：映射到 `$HOME`，经 GNU Stow 逐文件软链（`--no-folding`），改源即时生效。

本篇只讲**包内布局与配置层机制**（profile 结构、preset 声明、插件兼容门、自建插件不变量）。入口脚本的命令、旗标与实现契约见 [docs/scripts/agents/dsh.md](../../../../docs/scripts/agents/dsh.md)：wrapper 见 §dsh（wrapper），增强子命令见 §dsh web / §dsh update / §dsh tui。

## 目录与文件布局

| 路径                                            | 说明                                                                                                                                                           |
| ----------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `~/.local/share/dsh/`                           | `$DSH_HOME`，真实目录，配置文件逐个软链回本包（no-folding）。含 `cordis.patch.yml`、`.credentials.yaml`、`sessions/`、`storages/`                              |
| `.local/share/dsh/profiles/web/`                | Web Profile：`cordis.yml`（loader 配置）+ `cordis.patch.yml`（用户 patch 层）+ `package.json`、`pnpm-workspace.yaml`                                           |
| `.local/share/dsh/profiles/dsh-tui/`            | dsh-TUI Profile：`package.json`、`cordis.yml`、`cordis.patch.yml`、`pnpm-workspace.yaml`、`pnpm-lock.yaml` 副本 + `compatibility.json`（版本豁免授权表，见下） |
| `.local/share/dsh/profiles/agent-extensions/`   | 自建插件包（pi/omp 共享扩展的 DSH 移植）；web profile 以 `link:../agent-extensions` 引用                                                                       |
| `.local/share/dsh/profiles/web/preset-plugins/` | 自定义 preset 专用 `.mjs`（梁神模式的 tool-bootstrap 等 6 个），组合行以 `./preset-plugins/xxx.mjs` 相对 profile 目录引用                                      |
| `.local/share/agents/dsh/`                      | CLI 本体安装树（`$AGENTS_ROOT` 下）：源托管 `package.json`、`pnpm-workspace.yaml`、`pnpm-lock.yaml` 副本；`node_modules/` 是部署侧运行时产物                   |
| `.local/bin/dsh`                                | 唯一入口：注入 `DSH_HOME`/`AGENTS_ROOT`，`update`/`web`/`tui` 分发到同包 libexec（上游同名子命令被遮蔽为 Guix 增强版，原生行为直调 CLI 本体）                  |
| `.local/libexec/dsh-{web,update,tui}`           | 三个增强子命令实体（一包一入口，实现放 libexec）                                                                                                               |
| `.local/share/applications/dsh.desktop`         | 桌面入口，其 `StartupWMClass` 与窗口 `app_id` 成对绑定                                                                                                         |
| `.local/share/icons/hicolor/`                   | `48x48/apps/dsh.png` 栅格图标 + `scalable/apps/dsh.svg` 矢量母版                                                                                               |

> **stow 忽略规则**：`.credentials.yaml`（API 密钥）、`sessions/`、`storages/`、`node_modules/`、`.mimosa/` 被 `.stow-local-ignore` 排除。`pnpm-lock.yaml` 也在忽略之列（pnpm 的 Rust 端拒绝写软链 lockfile，部署侧必须是真实文件），但**仓库源里留有副本**（进 git 保证部署可复现），由每次 `dsh` 调用的断链自愈（安装树 + web profile 双目录）拷回同步——手动升级路径（改 `package.json` 后裸跑 `pnpm install`）不过 `dsh update`，靠前者兜底。

## 安装通道与 workspace 策略

- **安装机制**：CLI 本体经 pnpm 装在 `$AGENTS_ROOT/dsh/`，配置与状态留 `$DSH_HOME` 不动。手动升级路径是改源 `package.json` 版本 → 在安装树跑 `pnpm install` → 跑任意 `dsh` 命令触发 lockfile 回源；日常更新走 `dsh update`（见 [docs/scripts/agents/dsh.md §dsh update](../../../../docs/scripts/agents/dsh.md)）。`dsh update` 一条命令覆盖**本体 + web profile + dsh-tui profile** 三处 pnpm 项目，每处 `pnpm add` 后即刻回源 lockfile 并重建 stow 软链。
- **`pnpm-workspace.yaml` 三项策略**（本体、web profile、dsh-tui profile 各一份）：`minimumReleaseAge: 0` 适配预览期的日更版本（避开 pnpm 12 默认 1440 分钟 = 24h 的供应链冷却拦截）；`saveExact: true` 让一切 pnpm add 通道（含 `dsh plugin add`、上游 `dsh tui update` 走的也是 `dsh plugin add`）都写精确版本，根治 `^` 范围漂移；`allowBuilds` 批准 node-pty、koffi、protobufjs 等原生编译依赖（仅本体安装树；web 与 dsh-tui 两个 profile 当前 lock 树无需审批，只留注释）。显式 `pnpm add <pkg>@<ver>` 时 pnpm 会自行把冷却期内的版本写进 `minimumReleaseAgeExclude`，豁免不用手写。

## 插件管理（Web Profile）

加插件用 `dsh plugin --profile web add <pkg>@<ver>`：在 profile 目录跑 pnpm 并自动写入 `dsh.profile.bundles`。**必须锁精确版本**，否则依赖漂移会让插件与核心版本不兼容。

| 插件                        | 当前版本                | 说明                                                                                                                                                                                                                                                                             |
| --------------------------- | ----------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `dsh-context`               | 0.85.1                  | 上下文监控面板：Agent 组合、趋势、文件活动与 Agent 通信网络                                                                                                                                                                                                                      |
| `dshmarket`                 | 1.73.20                 | 插件市场：浏览、安装与更新社区插件                                                                                                                                                                                                                                               |
| `@xmanrui/dsh-im`           | `github:` 锁 commit     | IM 接入：微信、飞书、企微、钉钉、QQ、Telegram、WhatsApp、Slack、Discord、Matrix 连进 DSH；源 `github:ShineBreaker/dsh-im#<commit>`（用远端源而非 `link:` 本地路径，仓库搬家不断链）                                                                                              |
| `cc-safety-net`             | 2.7.13                  | 安全网：拦截敏感路径访问（`.env` 等 secret 文件）与危险命令模式                                                                                                                                                                                                                  |
| `dsh-dream-skin`            | 11.16.0                 | 换肤插件（`dream-skin` 行）                                                                                                                                                                                                                                                      |
| `dsh-skillopt`              | `github:` 锁 commit     | SkillOpt-Sleep：会话经验挖掘（monorepo 子目录 `plugins/dsh`）                                                                                                                                                                                                                    |
| `@local/dsh-process-guard`  | `link:` 本地            | 进程护栏（`link:` 外部绝对路径）                                                                                                                                                                                                                                                 |
| `dsh-soul-md`               | 0.12.5                  | 人设卡托管：persona card + 分层记忆注入（`soul:memory`），配置含瑞树人设卡                                                                                                                                                                                                       |
| `dsh-better-sidebar`        | 0.32.1                  | 侧栏增强：agent open tools 等                                                                                                                                                                                                                                                    |
| `ds-harness-remote`         | 0.6.5                   | 远程 Web UI（手机/平板远程访问）                                                                                                                                                                                                                                                 |
| `@mengyuly/dsh-ponytail`    | 0.4.3                   | Ponytail 懒惰高级工程师模式（模式档位 lite/full/ultra，`ponytail` 行配置默认档）                                                                                                                                                                                                 |
| `dsh-agent-extensions`      | `link:` 本地            | 自建插件，见「自建插件」                                                                                                                                                                                                                                                         |
| `@local/dsh-cache-compact`  | `link:` 本地            | 长会话闲置 1 小时后自动压缩，下次接续只读摘要 + 近期尾部；**每会话最多压一次**（数日志里的 `compaction/start`，重启后仍生效）。五项阈值既可在插件页表单改，也可写 profile patch `- id: cache-compact`                                                                            |
| `dsh-free-search`           | 0.9.53                  | 搜索插件（多引擎聚合）；web_fetch 走它的 `fs-quality-fetch` provider，fake-ip DNS 需在 profile patch 里配 `allowFakeIpCidrs`（见 profiles/web/cordis.patch.yml 末条）                                                                                                            |
| `dsh-agenote`               | 0.1.4                   | 知识库集成（会话注入 / turn 转交 / 斜杠命令）；源为 agenote monorepo 的 GitHub Release 资产 `.../releases/download/dsh-agenote-v0.1.4/dsh-agenote-0.1.4.tgz`。monorepo 子包走 npm 或 Release 资产，**不能用 `github:user/repo#ref:subdir`**——pnpm 的 git resolver 不认子目录后缀 |
| `@michengai/dsh-automation` | 1.0.27                  | 定时任务：每次触发开**全新会话**执行 prompt，逐任务工作区/模型/技能/权限，暂停/立即运行/运行历史；补 `dsh-schedule`（绑定原会话的提醒）缺的无人值守执行面                                                                                                                        |
| `dsh-opencode-go`           | 0.4.4（仅 TUI profile） | 订阅额度显示（Web profile 不装）                                                                                                                                                                                                                                                 |

> `dsh update` 写的精确版本（不带 `^`）与 `profiles/web/package.json` 一致（TUI 侧条目对 `profiles/dsh-tui/package.json`）；**表为本文件的静态快照**，与 `package.json` 不符时以后者为准。

> **本地 pnpm patch**：`dsh-free-search` 带一条 patch（`profiles/web/patches/dsh-free-search@0.9.53.patch`），把插件写死的 Chrome/128 UA 提到 141——Codeberg 按 UA 版本拦截，128 恒 403（`Access denied, old Chrome version.`），141 正常 200。升级该插件必须同步重做或移除这条 patch，否则 spec 对不上会让安装失败。pnpm 12 起 `patchedDependencies` 只读 `pnpm-workspace.yaml`，写进 `package.json` 的 `pnpm` 字段会被静默忽略。

### 兼容门（compat gate）

0.1.7-rc.1 起 `dsh-app-boot` 的 `evaluatePluginCompatibility` 在启动时按插件 manifest 的 `@deepseek-ai/dsh*` peer 范围做强制校验（`includePrerelease: true`，不读 `peerDependenciesMeta.optional`），不满足即**整 bundle skip**，只在 `web.log` 记 `skipping profile bundle`——boot 本身不受影响，页面表现为该插件功能整体缺失。

`dsh-find-plugin` 不在依赖里：其 peer 止步 `^0.1.7-alpha.1`，而上游最新 0.4.0 没有 0.2.x 适配线，compat 门恒拒，等下去不会自愈。**若上游日后发了 0.2.x 适配版**，用 `dsh plugin --profile web add <pkg>@<ver>` 装回；装卸都要三处同清（dependencies、`dsh.profile.bundles`、workspace 的 `minimumReleaseAgeExclude`），否则 pnpm 顶层残留旧副本。

> **semver 预发布区间的陷阱**：peer 范围写 `^0.1.0-rc.6` 时只匹配同 `0.1.0` 元组，永远够不到 `0.1.6-alpha.2`。降级判断先看这条。

### 插件不得把核心包写成 dependency

`@deepseek-ai/dsh-*` 在插件里必须声明为 **peer**，运行时由 dsh 统一解析到核心版本。写成 dependency 且范围够不到当前核心时，pnpm 会解析出一份**旧核心**，又因 `nodeLinker: hoisted` 把它平铺到 profile 顶层，**劫持所有插件的解析**，启动时成批报 `does not provide an export named <符号>`——各插件缺的符号不同，看着像一批插件同时损坏，实为同一个旧副本。

- **判定**：`ls profiles/web/node_modules/@deepseek-ai/`，正常只应有 `cordis`、`cosmokit`、`schemastery`、`dsh-brand`；出现 `dsh-llm` / `dsh-session` 等即中招。
- **修法**：移除该插件（dependencies、`bundles`、workspace 的 `minimumReleaseAgeExclude` 三处同清）后 `pnpm install`，顶层旧副本随之消失。
- **`dsh plugin rm` 会静默失败**：pnpm 子进程报错时终端可能只闪一下退出码，`package.json` 分毫未动；日志在 `.plugin-manager/logs/operation-*/pnpm.log` 但只记摘要不记 stderr。删除后必须用 `git diff` 那两处 + `ls node_modules/@deepseek-ai/` 验证，别信命令"跑过了"。

## 图标与桌面集成

- **图标查找**：`dsh.desktop` 用 `Icon=dsh` 主题名，图标按 hicolor 布局存放（`48x48/apps/dsh.png` + `scalable/apps/dsh.svg`）。SVG 是矢量母版，重新栅格化：

  ```bash
  cd dotfiles/mutable/agents/dsh/.local/share/icons/hicolor
  rsvg-convert -w 48 -h 48 scalable/apps/dsh.svg -o 48x48/apps/dsh.png
  ```

- **窗口 App ID 成对绑定**：`dsh web` 用 Chromium `--app=<url>` 拉无边框窗口（自动继承 Niri 圆角与阴影），并以 `--profile-directory=dsh` 把窗口 ID 固定为 `chrome-127.0.0.1__-dsh`，与 `dsh.desktop` 的 `StartupWMClass` **严格成对**——Wayland 下窗口 ID 只由 profile 目录名决定，改名须两处同改。该 profile 顺带隔离 dsh 的会话 cookie 与日常浏览器配置。

## 深入阅读（按需）

本文件只保留布局、安装与插件规则。以下细节按需读取：

- `../../../../docs/systems/dsh/invariants.md` — 自建插件移植面与六条不变量（改 agent-extensions 前必读）
- `../../../../docs/systems/dsh/presets.md` — 自定义 Agent preset 声明、dsh-TUI profile 与版本豁免
- `../../../../docs/systems/dsh/remote-auth.md` — 启动 token / cookie 握手、tailscale 远程访问与 401/403 判定
- `../../../../docs/systems/dsh/troubleshooting.md` — 端口、PTY、插件 boot、pnpm store/挂死等 8 类排障
