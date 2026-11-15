# dotfiles/mutable/ — GNU Stow 可变配置包

本目录管理**高频变动且需要 Git 版本备份**的应用配置。`immutable/` 走 Guix Home（构建 store 只读副本再软链 `$HOME`，改源后须 `blue home` 重建）；`mutable/` 由 GNU Stow **逐文件直链仓库源**，改源即时生效。

| 维度               | `immutable/`（不可变）              | `mutable/`（可变）                      |
| ------------------ | ----------------------------------- | --------------------------------------- |
| **部署方式**       | Guix Home 复制进 store 只读副本     | `blue stow` 直接软链仓库源              |
| **`$HOME` 侧形态** | 指向 store 的只读链接               | 真实目录 + 单文件软链（`--no-folding`） |
| **生效机制**       | 必须运行 `blue home` 重建           | 保存源码立即生效                        |
| **适用场景**       | 稳定系统与桌面组件（Niri、Fish 等） | 高频调试与动态应用（Emacs、DSH 等）     |

## 部署模型与机制

1. **`--no-folding`（默认形态）**：`$HOME` 侧各层级目录保持真实目录，只对具体配置文件建软链。这能防止应用运行期生成的日志、数据库与缓存（`logs/`、`state.db`、`sessions/`）意外写入 Git 仓库。
2. **`.stow-package`（包身份标记）**：含该文件的目录被 `blue stow-all` 识别为独立包。无标记的目录（`agents/`、`tools/`）视为分组目录，Stow 自动下钻扫描其子目录中的包。
3. **`.stow-local-ignore`（忽略规则）**：逐行写 Perl 正则（匹配路径结尾，支持 `#` 注释），用于排除包内运行时产物、构建缓存与临时文件。
4. **`.stow-folding`（目录折叠，按包 opt-in）**：有标记 → 目标目录整条变成指向源的软链；无标记 → 保持真实目录逐文件放链。**一个 `$HOME` 目录只能被一个包折叠**：两个包都想折叠同一目录时先部署者赢得该目录，后到者只能下探逐文件放链，形态静默退化为 no-folding。因此加标记前先确认目标目录没有被别的包占窝。

## 目录结构

<!-- structor:begin depth=2 -->

<!-- 此树形目录由 structor 自动生成，请勿手动编辑。 -->

```
mutable/
├── agenote/
│   ├── .config/
│   ├── .stow-local-ignore
│   └── .stow-package
├── agents/
│   ├── dsh/
│   ├── lazydsh/
│   ├── skills/
│   └── zcode/
├── emacs/
│   ├── .config/
│   ├── .local/
│   ├── .stow-local-ignore
│   └── .stow-package
├── herdr/
│   ├── .config/
│   └── .stow-package
├── tools/
│   ├── adhoc-services/
│   ├── appimage-run/
│   ├── hotspot/
│   ├── secrets/
│   └── toolbox/
└── wu/
    ├── .config/
    ├── .stow-folding
    └── .stow-package
```

<!-- /structor -->

## 纳管软件包列表

| 软件包                 | 部署目标                                                                                                                          | 说明与手册                                                                                                                                                                                               |
| ---------------------- | --------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `emacs`                | `~/.config/emacs/`                                                                                                                | UniEmacs 子模块（上游独立仓库），插件包由 `source/config.org` 的 `<<emacs-packages>>` 提供，详见子模块内的 [AGENTS.md](emacs/.config/emacs/AGENTS.md)                                                    |
| `wu`                   | `~/.config/wu/`                                                                                                                   | Zed fork 编辑器配置（settings/tasks/themes；`.stow-folding` 整目录折叠，UI 原子写直接落仓库）                                                                                                            |
| `agents/dsh`           | `~/.local/share/dsh/`（配置/状态）+ `~/.local/share/agents/dsh/`（CLI 安装树）+ `~/.local/bin/dsh` + 图标/desktop 项              | DeepSeek Harness 配置层与 CLI（update/web/tui 为 Guix 增强子命令），详见 [dsh/AGENTS.md](agents/dsh/AGENTS.md)；入口手册 [dsh.md](../../docs/scripts/agents/dsh.md)                                      |
| `agents/lazydsh`       | `~/.local/share/agents/lazydsh/`（pnpm 安装树）                                                                                   | 独立 TUI lazydsh（`dsh tui` 承载体，取代 dsh-tui 插件，无独立 `~/.local/bin` 入口），手册 [lazydsh.md](../../docs/scripts/agents/lazydsh.md)                                                             |
| `agents/hermes`        | `~/.local/bin/hermes-install` + `~/.local/share/adhoc-services/hermes-gateway.scm` + `~/.local/share/applications/hermes.desktop` | distrobox 容器（`my-distrobox`）内的 hermes 安装与 gateway 定义；服务由 `adhoc-services` 托管，排障见 [hermes-gateway-shepherd-service.md](../../docs/archive/hermes/hermes-gateway-shepherd-service.md) |
| `agents/skills`        | `~/.agents/skills/` + `~/.local/bin/askill`                                                                                       | 第三方技能锁（`skills-lock.json`）、自建技能与 `askill` 管理器（手册 [askill.md](../../docs/scripts/agents/askill.md)）                                                                                  |
| `agents/zcode`         | `~/.zcode/`                                                                                                                       | ZCode 配置与子智能体规则，详见 [zcode/.../AGENTS.md](agents/zcode/.zcode/AGENTS.md)                                                                                                                      |
| `agenote`              | `~/.config/agenote/`                                                                                                              | 知识库同步锁与同步脚本（zcode 插件由 `agents/zcode` 包提供）                                                                                                                                             |
| `tools/secrets`        | `~/.local/share/keys/` + `~/.local/bin/secrets`                                                                                   | Age 密钥对与 `secrets` 命令（加密/解密/编辑/fzf 菜单/剪贴板），详见 [secrets/AGENTS.md](tools/secrets/AGENTS.md)；机制见 [secrets.md](../../docs/systems/secrets.md)                                     |
| `tools/appimage-run`   | `~/.local/bin/appimage-run`                                                                                                       | AppImage 运行器（子模块）                                                                                                                                                                                |
| `tools/toolbox`        | `~/.local/bin/toolbox` + `~/.local/share/toolbox/`                                                                                | 自研工具统一入口（fzf 清单），详见 [toolbox/AGENTS.md](tools/toolbox/AGENTS.md)；手册 [toolbox.md](../../docs/scripts/repo/toolbox.md)                                                                   |
| `tools/adhoc-services` | `~/.local/bin/adhoc-services`                                                                                                     | 外部服务目录管理：扫描 `~/.local/share/adhoc-services/<名称>.scm` 交给 shepherd，见 `source/config.org` 的「ad-hoc 外部服务」                                                                            |

## `.local/bin` 入口准入规则

mutable 包的 `~/.local/bin` 入口遵循**一包一入口**（规则成文防回潮），由 `toolbox check` 阻断级执法。

1. **一包一入口**：每个 stow 包默认只在 `.local/bin/` 放一个入口文件，其余实现放包内 `.local/libexec/`，由主入口 case 分发子命令（范本：[agents/dsh](agents/dsh/.local/bin/dsh) 的 wrapper）。
2. **先论证挂靠**：新增入口前必须先论证无法作为现有工具的子命令挂靠；直接新建独立入口视为违规。
3. **禁止新增 `*-update` 入口文件**：更新逻辑一律实现为 `tool update` 子命令。
4. **`*-acp` 协议入口豁免**：外部 ACP host（Zed 等）按命令名寻址 agent，无法子命令化，允许作为包内第二入口；头注释须说明约束来源，`toolbox check` 对其自动豁免。
5. **拦截即遮蔽须写明**：主入口分发与上游 CLI 已有同名子命令撞名时（如 `dsh update`），分发处头注释必须写明「拦截即覆写」及原生行为的直调触达路径（范本：[dsh wrapper](agents/dsh/.local/bin/dsh) 头注释）。
6. **例外声明**：确无法子命令化的入口（如上游子命令语义撞车、不可遮蔽）在包根 `.bin-entries-allow` 声明，每行「入口名 # 理由」，理由不可省略。
7. **登记对账**：原创工具新入口须同步登记 `tools.yaml`（`toolbox check` 对账）；子命令化工具条目挂主命令名下，usage 写子命令形态。
8. **执法**：`toolbox check` 的一包一入口检测为阻断级——包内入口计入数 > 1 或豁免缺理由即非零退出（`*-acp` 自动豁免不计入；immutable 包不在检测范围）。

## 深入阅读（按需）

- [新增 pnpm 系 agent](../../docs/scripts/agents/new-pnpm-agent.md) — 安装根约定、wrapper 模板、部署与登记步骤
- [stow 常用操作](../../docs/scripts/repo/stow.md) — 部署、重建、撤销与新增包骨架
