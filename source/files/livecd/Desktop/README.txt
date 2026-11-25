Guix Rescue / Install Live
==========================

账户：live / root 密码均锁定；桌面自动登录 live（SSH 默认关闭）
tty3-6 由安装器自动登录 root 救援 shell（Ctrl-Alt-F3 切换，Ctrl-Alt-F7 回桌面）

联网
----
托盘图标（nm-applet）点选 WiFi，或终端跑：nmtui

救砖（修复本机已装的 Guix 系统）
------------------------------
  rescue-chroot.sh status               # 查看解锁/挂载状态（只读，安全）
  rescue-chroot.sh mount /mnt           # 解密 LUKS + 挂全部子卷（默认 dry-run，确认后执行）
  rescue-chroot.sh chroot /mnt          # 进 chroot 修系统
  rescue-chroot.sh umount /mnt          # 逆序卸载
  # desktop 的 live 用户不能执行 root 救援动作；请切换到 tty3-6 的 root 救援 shell。
详细手册：~/Guix-configs/docs/operations/rescue-chroot.md

装机（全新安装本仓库配置）
------------------------
  cp -r ~/Guix-configs ~/cfg            # 骨架文件只读，先复制可写副本
  # 分区/加密/挂载好目标盘到 /mnt 后：
  cd ~/cfg && ./tools/emergency-blue.sh init /mnt
  # 或跑图形化安装器：sudo guix-system-installer
手册：~/Guix-configs/docs/operations/emergency-blue.md

常用排障
--------
  smartctl -a /dev/nvme0n1              # 磁盘健康
  btrfs check /dev/mapper/root          # Btrfs 检查（勿加 --repair 除非走投无路）
  efibootmgr -v                         # 启动项
  dmesg | less                          # 内核日志
  info guix                             # Guix 手册（离线）
