# dotfiles 总览

本目录是用户级配置源，按变动频率分两套互补的部署模型。**`immutable/`（只读固化）**经 Guix Home 的 `home-dotfiles-service-type`（`layout 'stow`）部署，构建时复制进 `/gnu/store` 只读副本再软链到 `$HOME`，改源后必须 `guix-center home` 重建才生效；入口声明在 [lib/home/dotfiles.scm](../lib/home/dotfiles.scm) 的 `%home-dotfiles-services`（`directories`/`packages`/`excluded`）。**`mutable/`（即时直链）**经 GNU Stow 直链仓库源码，改源即时生效，承载高频变动的应用配置（Emacs、Agenote、DSH、Toolbox 等），详见 [mutable/AGENTS.md](mutable/AGENTS.md)。

子模块清单以 `.gitmodules` 为准，请勿直接编辑子模块内部文件（用户明确点名时除外）。

## 目录结构

<!-- structor:begin depth=2 -->

<!-- 此树形目录由 structor 自动生成，请勿手动编辑。 -->

```
dotfiles/
├── immutable/
│   ├── agents/
│   ├── desktop/
│   ├── nosdshell/
│   ├── system/
│   ├── terminal/
│   └── utilities/
└── mutable/
    ├── agenote/
    ├── agents/
    ├── emacs/
    ├── herdr/
    ├── nosdshell/
    ├── tools/
    └── wu/
```

<!-- /structor -->

## 子目录指引

| 子目录                 | AGENTS.md | 主要职责                                                                         |
| ---------------------- | --------- | -------------------------------------------------------------------------------- |
| `immutable/agents/`    | 有        | 跨 Agent 共享基础设施：Context 上下文注入                                         |
| `immutable/desktop/`   | 有        | 桌面环境：Niri、xdg-desktop-portal、Flea、Rofi、XFCE 辅助配置                  |
| `immutable/nosdshell/` | 有        | 主题与外观适配（nosd-helpers portal 启动入口、mode.d hook、模板渲染、Niri 片段） |
| `immutable/system/`    | 有        | 系统级用户态配置：容器策略、PipeWire 音频、XDG 用户目录                         |
| `immutable/terminal/`  | 有        | 终端工具链：Fish、Kitty、Starship、Btop、Atuin 等                                |
| `immutable/utilities/` | 有        | 常用工具与开发环境：Fcitx5/Rime、Git、Pnpm、GnuPG、WinApps                       |
| `mutable/`             | 有        | Emacs、Agenote、DSH、Secrets、Toolbox、nosdshell 等可变配置包                    |
