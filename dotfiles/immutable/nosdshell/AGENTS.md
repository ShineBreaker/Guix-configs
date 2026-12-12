# nosdshell 桌面外观层

随 `home-dotfiles-service-type` 部署到 `$HOME`，为 nosdshell 提供主题钩子、门户后端与 Niri 的 nosdshell 专用设置。nosdshell 自身的用户配置（`~/.config/nosdshell/`）不在这里，理由见末节。

## 目录结构

<!-- structor:begin depth=3 -->

<!-- 此树形目录由 structor 自动生成，请勿手动编辑。 -->

```
nosdshell/
├── .config/
│   ├── darkman/
│   │   ├── config/
│   │   ├── script/
│   │   └── config.yaml
│   └── niri/
│       └── settings/
└── .local/
    ├── libexec/
    │   ├── nosd-portal-run
    │   └── theme-common.sh
    └── share/
        ├── dark-mode.d/
        ├── dbus-1/
        ├── icons/
        ├── light-mode.d/
        └── xdg-desktop-portal/
```

<!-- /structor -->

## 关键约定

- **darkman 主题模板**：`~/.config/darkman/config/` 下的 GTK 2/3/4、Qt5ct、Qt6ct 配置是带 `$$变量$$` 占位符的模板，darkman 明暗切换时由 `config.yaml` 挂的 `set-theme.sh` 按 `script/config.json` 渲染到 `~/.config/` 对应位置（先删后写，目标可以是 Store 软链）。kitty、foot 等其余应用的配色由 nosdshell 模板管线负责，不在本包。
- **渲染脚本**：`~/.local/libexec/nosd-portal-run` 与 `theme-common.sh` 是 nosd-helpers 的入口与公共函数，被 `mode.d` 钩子与门户服务调用。
- **门户后端**：`~/.local/share/xdg-desktop-portal/portals/nosdshell.portal` 与 `dbus-1/services/` 下的 service 文件把 `Settings` 门户指向 `nosd-portal-run`；`desktop/` 包的 `portals.conf` 决定路由顺序。
- **Niri 片段**：`~/.config/niri/settings/special.kdl` 与 `key-bindings-wm.kdl` 由 `desktop/` 包的 `config.kdl` 以 `include` 引入，被 nosdshell 覆盖的键位与窗口规则放这里，不改 `desktop/` 的主配置。

## 修改与生效

- 改源后须 `guix-center home` 重建，部署进 Store 只读副本再软链到 `$HOME`。
- `special.kdl` 可 `niri msg action load-config-file` 热重载；主题模板改动触发一次明暗切换（或直接跑 `set-theme.sh dark`）即重新渲染；门户与脚本改动须重启对应进程或重新登录。

## 明确排除：`~/.config/nosdshell/` 本体

`settings.json`、`colors.json`、`plugins.json`、`user-templates.toml` 与 `plugins/`、`colorschemes/` 都不进本包：

- `settings.json` 在每次界面改动时由 Quickshell `FileView.writeAdapter` 写盘，`colors.json` 每次启动由 `AppThemeService.generate()` 按壁纸/预定义方案重算，`plugins.json` 在插件启停时改写，`user-templates.toml` 由设置面板在缺失或为空时生成。这些路径一旦是指向 Store 的只读软链，原子写会把软链替换成实体文件，或在写只读目标时静默失败，仓库副本随之失效。
- 因此它们归 `dotfiles/mutable/nosdshell/`，用 stow 整目录折叠直链仓库，保存即入库，详见该包 [AGENTS.md](../../mutable/nosdshell/AGENTS.md)。
- `plugins/`、`colorschemes/` 是程序下载的第三方内容，`settings.json.bak-*` 是迁移备份，均不入任何轨。
