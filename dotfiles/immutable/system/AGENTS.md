# 系统级用户态配置

本目录部署到 `~/.config/`，覆盖容器策略、PipeWire/WirePlumber 音频与 XDG 用户目录。

## 目录结构

<!-- structor:begin depth=2 -->

<!-- 此树形目录由 structor 自动生成，请勿手动编辑。 -->

```
system/
└── .config/
    ├── containers/
    ├── pipewire/
    ├── wireplumber/
    ├── user-dirs.dirs
    └── user-dirs.locale
```

<!-- /structor -->

## 关键约定

- **碎片按文件名排序加载**：PipeWire 与 WirePlumber 分别用 `pipewire.conf.d/`、`wireplumber.conf.d/`，文件名即加载顺序。WirePlumber 0.5 的 Lua 脚本须在 `wireplumber.components` 显式注册才生效，放进 `scripts/` 目录不会自动加载。
- **Containers**：`containers/policy.json` 决定镜像拉取的签名验证策略。
- **XDG 用户目录**：`user-dirs.dirs` 与 `user-dirs.locale` 由 `xdg-user-dirs` 读取。

## 修改与生效

- **通用**：改源后须 `guix-center home` 重建（部署进 Store 只读副本）。
- **音频**：改 `pipewire.conf.d/` 或 `wireplumber.conf.d/` 后 `herd restart pipewire`。
- **用户目录**：改 `user-dirs.dirs` 后跑 `xdg-user-dirs-update` 或重新登录会话。
- **containers**：`policy.json` 只作用于后续镜像拉取，随部署生效，不必重启容器。
