;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/kernel.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu packages video)
             (nongnu packages firmware)
             (nongnu packages linux)
             (nongnu system linux-initrd)
             (gnu packages firmware)
             (gnu packages linux)
             (gnu services sysctl))

;; 机器查询层唯一的条件分支（STRUCTURE.md S5 的已裁决例外）：initrd 是求值
;; 产物，microcode-initrd 是包对象，档案只能存纯数据，写不成 (machine-required
;; 'initrd) 的查表。分支留在这里：档案的 microcode 键为 none 时给空 initrd。
;; 换机改档案的 microcode 键时要一并看这段 if，耦合写在档案那侧的注释里。
(define %system-initrd
  (if (eq? (machine-ref 'microcode) 'none)
               '()
               microcode-initrd))

;; 固件取自 nonguix 频道：蓝牙、linux-firmware、OVMF（虚拟机 EFI）与 SOF 音频
;; 拓扑。微码不在这里，由 %system-initrd 按机器档案的 microcode 键决定。
(define %system-firmware
  (list bluez-firmware linux-firmware ovmf-x86-64 sof-firmware))

;; 本机定制的 CachyOS 内核。包定义、通用桌面档与设备裁剪清单在
;; lib/shared/linux-cachyos.scm 与 files/kernel/。
(define %system-kernel
  linux-cachyos)

;; resume= 传裸 UUID，带 UUID= 前缀时 initrd 的 %uuid-rx 不匹配，会退化为按卷标
;; 查找并空等约 20 秒。preempt=lazy 与 threadirqs 配合 @audio 实时优先级减少
;; XRUN；zswap 用 zstd 压缩池（上限 35%）。平台相关参数（kvm_intel.*、
;; snd-intel-dspcfg.*、module_blacklist=xe）不写死在这里，读机器档案的
;; kernel-hardware-arguments，换平台只改档案。
(define %system-kernel-arguments
  (append (list (string-append "resume=" (machine-required 'swap-uuid)))
            (machine-required 'kernel-hardware-arguments)
            (list "kvm.ignore_msrs=1"
                  "kvm.report_ignored_msrs=0"
                  "loglevel=0"
                  "modprobe.blacklist=wacom,hid_uclogic"
                  "nowatchdog"
                  "preempt=lazy"
                  "quiet"
                  "threadirqs"
                  "zswap.compressor=zstd"
                  "zswap.enabled=1"
                  "zswap.max_pool_percent=35")
            %default-kernel-arguments))

;; 可加载模块：v4l2loopback 给 OBS 虚拟摄像头，kvmfr 给 Looking Glass 共享内存。
;; udev 规则把 /dev/kvmfr* 的属组设为 kvm，特权 libvirtd 下 QEMU 以 nobody:kvm
;; 运行也能读写，重建后不必手工 chown。
(define %system-kernel-loadable-modules
  (list v4l2loopback-linux-module
                                  kvmfr-linux-module))

;; 桌面高并发与低延迟调优：放宽 inotify 实例与句柄上限（Electron 每个进程建多个
;; 实例，默认 128 易占满导致 EMFILE）；page-cluster=0 契合 zswap 单页读写，拉长
;; 脏页回写减少空闲 SSD 唤醒，max_map_count 满足 Wine/Proton；BBR 加 fq 与放大
;; TCP 缓冲跑满高 BDP 链路。kernel.sysrq 必须走 sysctl：写成内核命令行参数内核
;; 不认（/proc/sys/kernel/sysrq 仍为 0）。不可写已移除的键，否则 sysctl --load
;; 返回非零、开机服务判失败。
(define %system-sysctl-services
  (list (simple-service 'extend-sysctl sysctl-service-type
                           '(("fs.inotify.max_user_instances" . "1024")
                             ("fs.inotify.max_user_watches" . "524288")
                             ("fs.file-max" . "2097152")
                             ("fs.nr_open" . "2097152")
     
                             ("vm.compaction_proactiveness" . "0")
                             ("vm.dirty_writeback_centisecs" . "1500")
                             ("vm.max_map_count" . "2147483642")
                             ("vm.page-cluster" . "0")
                             ("vm.page_lock_unfairness" . "1")
                             ("vm.stat_interval" . "120")
                             ("vm.vfs_cache_pressure" . "50")
                             ("vm.watermark_scale_factor" . "125")
     
                             ("net.core.default_qdisc" . "fq")
                             ("net.core.netdev_max_backlog" . "5000")
                             ("net.core.rmem_default" . "524288")
                             ("net.core.rmem_max" . "16777216")
                             ("net.core.wmem_default" . "524288")
                             ("net.core.wmem_max" . "16777216")
                             ("net.ipv4.ip_forward" . "1")
                             ("net.ipv4.tcp_congestion_control" . "bbr")
                             ("net.ipv4.tcp_ecn" . "2")
                             ("net.ipv4.tcp_fastopen" . "3")
                             ("net.ipv4.tcp_mtu_probing" . "1")
                             ("net.ipv4.tcp_notsent_lowat" . "16384")
                             ("net.ipv4.tcp_rmem" . "4096 131072 16777216")
                             ("net.ipv4.tcp_wmem" . "4096 65536 16777216")
                             ("net.ipv6.conf.all.forwarding" . "1")
     
                             ("kernel.numa_balancing" . "0")
                             ("kernel.sched_autogroup_enabled" . "1")
                             ("kernel.sysrq" . "1")))))
