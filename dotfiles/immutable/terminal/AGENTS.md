# 终端工具链配置

本目录部署到 `~/.config/`，覆盖 Fish、Kitty、Btop、Fastfetch、Atuin 与 Starship。

## 目录结构

<!-- structor:begin depth=2 -->

<!-- 此树形目录由 structor 自动生成，请勿手动编辑。 -->

```
terminal/
└── .config/
    ├── atuin/
    ├── btop/
    ├── fastfetch/
    ├── fish/
    ├── kitty/
    └── starship.toml
```

<!-- /structor -->

## 关键约定

- **Fish**：`conf.d/` 碎片按字母序加载，数字前缀只用于固定执行顺序（逐文件契约见 `docs/scripts/terminal/fish-conf-d.md`）；自定义函数放 `functions/<name>.fish`，已建函数的手册见 `docs/scripts/terminal/fish-functions.md`（run / retry / screen-off / git-resign / jbuild·jrun），`denv` 自成一篇见 `denv.md`。
- **TERM**：Kitty 用默认 `TERM=xterm-kitty`；不要把终端原生 TERM 覆写成通用值（会丢掉真彩色与键盘协议）。
- **Tab 补全是硬性联动**：在 `tools/`、`.local/bin/` 或 `functions/` 新增可执行脚本/函数时，必须同步写 `.config/fish/completions/<name>.fish`（`complete -c <name> ...`）。例外：`blue`（动态跟随仓库）、`denv`（独立维护）。

## 修改与生效

- **通用**：改源后须 `guix-center home` 重建（部署进 Store 只读副本）。
- **Fish**：新开终端窗口即刻读取最新配置。
- **其余随启动读取**：配置由进程启动时载入，改动需重启对应程序。
