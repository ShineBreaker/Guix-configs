# 开发工具与实用程序配置

本目录部署到 `~/.config/` 与 `~/.local/`，覆盖 Fcitx5 输入法、Git、GnuPG 与 WinApps。

## 目录结构

<!-- structor:begin depth=2 -->

<!-- 此树形目录由 structor 自动生成，请勿手动编辑。 -->

```
utilities/
├── .config/
│   ├── fcitx5/
│   ├── git/
│   ├── npm/
│   ├── wget/
│   └── winapps/
└── .local/
    ├── bin/
    ├── share/
    └── state/
```

<!-- /structor -->

## 关键约定

- **Fcitx5 行为按 conf 文件分**：`conf/classicui.conf` 管候选窗外观（Material-Color-Teal 主题、`UseDarkTheme=True` 暗色跟随、`PerScreenDPI=False`），其余子系统各占 `conf/` 下一个文件，输入法集在 `profile/`。
- **Git**：`~/.config/git/gitmessage` 是全局 commit message 规范模板（仓库根 `AGENTS.md` 的提交规范以它为准）；`hooks/` 是 `core.hooksPath` 指名的全局 git hook 目录：`commit-msg` 只在 agent 会话内校验 header 骨架与整条消息 ≤ 100 字符（人工提交放行，仅在身份与远端平台串台时提示），`forward-to-repo-hook` + 具名 stub 对两种会话都转发仓库自身 hook。判定规则见 `docs/scripts/repo/git-hooks.md`。
- **WinApps**：`winapps.conf` 与 `compose.yaml` 不含凭据；运行前必须从受保护的运行时环境导出 `RDP_PASS`（FreeRDP）与 `WINAPPS_PASSWORD`（Windows 容器初始化），缺失时启动即中止。改 `winapps.conf` 或 `compose.yaml` 后需重新初始化对应 Windows 虚拟机。
- **WinApps 看门狗**：`.local/bin/winapps-watchdog` 由 Home Shepherd 直接启动，使用 Guile 调用固定的 Podman/QEMU 探测协议；冻结确认后先发 NMI，恢复窗口结束仍未恢复才执行 `system_reset`。
- **Tab 补全联动**：在 `.local/bin/` 新增 CLI 脚本时，须同步在 `dotfiles/immutable/terminal/.config/fish/completions/<name>.fish` 添加补全。

## 修改与生效

- **通用**：改源后须 `blue home` 重建（部署进 Store 只读副本），不需要 `blue rebuild`。
- **其余随进程启动读取**：配置由进程启动时载入，改动需重启对应程序。
