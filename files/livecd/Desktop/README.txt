Guix Rescue / Install Live
==========================

账户：live / root 密码均锁定；桌面自动登录 live（SSH 默认关闭）
tty3-6 由安装器自动登录 root 救援 shell（Ctrl-Alt-F3 切换，Ctrl-Alt-F7 回桌面）

联网
----
托盘图标（nm-applet）点选 WiFi，或终端跑：nmtui

救砖（修复本机已装的 Guix 系统）
------------------------------
  # 先克隆或从介质接入自己的完整配置仓库，救援工具都在仓库里：
  git clone <你的仓库> ~/repo  && cd ~/repo     # 或挂载备份介质后 cd 进去
  ./tools/rescue-chroot.sh status               # 查看解锁/挂载状态（只读）
  ./tools/rescue-chroot.sh mount /mnt           # 解密 LUKS + 挂全部子卷（默认 dry-run，确认后执行）
  ./tools/rescue-chroot.sh chroot /mnt          # 进 chroot 修系统
  ./tools/rescue-chroot.sh umount /mnt          # 逆序卸载
  # desktop 的 live 用户不能执行 root 救援动作；请切换到 tty3-6 的 root 救援 shell。
详细手册：仓库里 docs/operations/rescue-chroot.md

装机（全新安装本仓库配置）
------------------------
  运行安装器，或从单独介质打开自己的完整配置仓库（镜像不带个人配置）。
  已复核 UUID、目标盘并挂载到 /mnt 后，由操作者在仓库中运行 ./apply.scm init /mnt。
手册：仓库里 docs/operations/emergency-apply.md

常用排障
--------
  smartctl -a /dev/nvme0n1              # 磁盘健康
  btrfs check /dev/mapper/root          # Btrfs 检查（勿加 --repair 除非走投无路）
  efibootmgr -v                         # 启动项
  dmesg | less                          # 内核日志
  info guix                             # Guix 手册（离线）
