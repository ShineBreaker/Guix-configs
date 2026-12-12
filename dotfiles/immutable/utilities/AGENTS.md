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
- **WinApps**：`winapps.conf` 与 `compose.yaml` 不含凭据；Windows 账户密码存放在 age 密文 `winapps`（`RDP_PASS` 供 FreeRDP、`WINAPPS_PASSWORD` 供容器初始化），由 `winapps.conf` 启动时经 `~/.local/bin/secrets env winapps` 载入并导出。不能依赖 shell 导出变量：WinApps 在 `source` 配置前把 `RDP_PASS` 重置为空。密文缺失、私钥不可用或 `age` 不在 `PATH` 时启动即中止。FreeRDP 3.32 起会走会话的 `https_proxy`，因此 `winapps.conf` 把 `127.0.0.1` 与运行时解析到的容器地址追加进 `NO_PROXY`，只放行 RDP 终点而不影响镜像拉取。改 `winapps.conf` 需 `guix-center home` 重建；改 `compose.yaml` 需重建容器。更换 Windows 密码时执行 `secrets set winapps RDP_PASS "<新密码>"` 与同一命令改 `WINAPPS_PASSWORD`。
- **WinApps 看门狗**：`.local/bin/winapps-watchdog` 由 Home Shepherd 直接启动，使用 Guile 调用固定的 Podman/QEMU 探测协议；冻结确认后先发 NMI，恢复窗口结束仍未恢复才执行 `system_reset`。
- **Tab 补全联动**：在 `.local/bin/` 新增 CLI 脚本时，须同步在 `dotfiles/immutable/terminal/.config/fish/completions/<name>.fish` 添加补全。

## 修改与生效

- **通用**：改源后须 `guix-center home` 重建（部署进 Store 只读副本），不需要 `guix-center rebuild`。
- **其余随进程启动读取**：配置由进程启动时载入，改动需重启对应程序。
