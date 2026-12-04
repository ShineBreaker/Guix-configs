# G4c 散文迁移映射：config.org 章节 → 实体文档位

生成自 source/config.org 的章节树与 #+name: 块扫描。执行规则见 docs/design/STRUCTURE.md 零点五节：
- 每节散文压缩为 define 上方紧贴的前导 `;;` 注释块（无空行隔开才算文档位）。
- 操作命令保留原文，推理散文保留结论，演进史删除。
- 导航索引表不迁移（UI 侧栏即导航）。noweb 开关不迁移文本形态。
- 散文只进注释不碰代码，与 derivation 无关，但插入前确认同文件无未提交的 W23/G3 工作。

## 章节 → 命名块 → 归属文件（归属列待执行时逐块核对填写）

| org 行 | 命名块 | 所在章节 | 归属文件（执行时填） |
|---|---|---|---|
| 32 | maint-check | 维护操作 | |
| 39 | maint-dry-rebuild | 维护操作 | |
| 46 | maint-build | 维护操作 | |
| 59 | modules | 模块导入 | |
| 197 | custom-defines | 全局 define | |
| 215 | home-daemon-service-helpers | 服务构造函数 | |
| 251 | root-daemon-service-helpers | 服务构造函数 | |
| 280 | root-one-shot-service-helpers | 服务构造函数 | |
| 315 | cachyos-kernel | CachyOS 内核 | |
| 325 | other-def-packages | 其他自定义包 | |
| 375 | custom-packages-list | 包列表 | |
| 391 | main | 配置文件骨架 | |
| 479 | bootloader-configs | Bootloader | |
| 508 | filesystem-defines | FileSystems | |
| 612 | kernel-configs | 内核相关参数设置 | |
| 651 | v4l2loopback-conf | 内核模块加载 | |
| 656 | kernel-module-services | 内核模块加载 | |
| 711 | sysctl-services | sysctl 调优 | |
| 753 | pam-limits-services | 音频实时优先级 | |
| 775 | packages-list | Packages | |
| 845 | machine-id-service | 持久 machine-id | |
| 891 | cleanup-tmp-services | 开机清空 /tmp | |
| 921 | data-dirs-services | /data 权限与 XDG 目录 | |
| 950 | trash-utab-services | 回收站放行（utab 注入） | |
| 1016 | networking-services | 服务装配 | |
| 1133 | mihomo-run | mihomo 启动包装 | |
| 1237 | nm-dispatcher-trusted-connection | NM dispatcher 脚本 | |
| 1344 | nftables-reconcile | NM dispatcher 脚本 | |
| 1423 | nftables-conf | nftables 规则集 | |
| 1505 | udev-static-rules | 静态规则 | |
| 1570 | tuned-services | tuned 调优与电源档位 | |
| 1599 | ppd-profile-switch-services | tuned 调优与电源档位 | |
| 1667 | usb-power-services | USB autosuspend 策略 | |
| 1687 | kmscon-services | KMS 控制台 | |
| 1712 | smartd-conf | root 服务与定时任务 | |
| 1717 | root-services | root 服务与定时任务 | |
| 1845 | nix-ld-services | nix-ld 运行时库 | |
| 1892 | virtualization-services | 虚拟化服务 | |
| 1977 | udisks-mount-options-conf | 桌面服务 | |
| 1984 | kanata-service | 桌面服务 | |
| 1991 | desktop-services | 桌面服务 | |
| 2153 | 50-hibernate.rules | hibernate polkit 规则 | |
| 2173 | guix-substitutes | Guix 下载源 | |
| 2205 | information-configs | Users 与主机信息 | |
| 2212 | users-config | Users 与主机信息 | |
| 2254 | desktop-packages-list | 桌面环境相关软件包 | |
| 2307 | terminal-packages-list | 终端相关软件包 | |
| 2335 | devtools-packages-list | 开发环境相关软件包 | |
| 2439 | user-packages-list | 其他软件包 | |
| 2517 | fish-services | Fish 服务 | |
| 2542 | fish-cfg | Fish 服务 | |
| 2621 | emacs-services | Emacs 服务 | |
| 2630 | emacs-packages | Emacs 服务 | |
| 2729 | essential-desktop-services | 桌面常驻组件 | |
| 2768 | winapps-watchdog-service | 桌面常驻组件 | |
| 2799 | clipsync | clipsync 剪切板桥接 | |
| 3011 | flatpak-app-install | flatpak 应用清单 | |
| 3087 | adhoc-services | ad-hoc 外部服务 | |
| 3107 | cpu-dma-latency-service | cpu-dma-latency | |
| 3125 | cpu-dma-latency | cpu-dma-latency | |
| 3140 | ac-cpu-dma-policy | cpu-dma-latency | |
| 3198 | logind-lock-bridge-service | logind 锁屏桥接 | |
| 3211 | logind-lock-bridge | logind 锁屏桥接 | |
| 3263 | timer-services | 计时器服务 | |
| 3303 | kb-backup-services | 计时器服务 | |
| 3320 | kb-backup-script | kb-backup 备份脚本 | |
| 3391 | dotfile-services | dotfiles 管理服务 | |
| 3431 | home-files-services | 文件管理服务 | |
| 3448 | extend-environment-variables | 软件相关的环境变量 | |
| 3482 | xdg-basedir-env-vars | XDG 规范变量 | |
| 3528 | environment-variable-services | 环境变量汇总 | |
| 3563 | user-desktop-services | 全局服务 | |
| 3602 | default-applications | 默认应用程序关联 | |
| 3698 | font-services | Font | |
| 3731 | live-common | Live ISO | |
| 3858 | live-iso-desktop | Live ISO | |
| 3972 | live-iso-minimal | Live ISO | |
