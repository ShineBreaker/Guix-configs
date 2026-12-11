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

;; initrd 微码
;; 微码 initrd 在此按机器档案的 microcode 键分支，档案只存纯数据；换键时一并看这段 if
(define %system-initrd
  (if (eq? (machine-ref 'microcode)
           'none)
      '() microcode-initrd))

;; 固件清单
;; 取自 nonguix：蓝牙、linux-firmware、OVMF 与 SOF 音频，微码由 %system-initrd 决定
(define %system-firmware
  (list bluez-firmware linux-firmware ovmf-x86-64 sof-firmware))

;; 系统内核
;; 定制 CachyOS 内核，定义见 lib/shared/linux-cachyos.scm 与 files/kernel/
(define %system-kernel
  linux-cachyos)

;; 内核参数
;; 启动参数，平台相关项读机器档案的 kernel-hardware-arguments，不在此写死
(define %system-kernel-arguments
  ;; resume= 传裸 UUID，带 UUID= 前缀时 initrd 不匹配，会退化为按卷标查找并空等约 20 秒
  (append (list (string-append "resume="
                               (machine-required 'swap-uuid)))
          ;; 平台相关参数（kvm_intel.*、snd-intel-dspcfg.*、module_blacklist=xe）读自机器档案
          (machine-required 'kernel-hardware-arguments)
          (list "kvm.ignore_msrs=1"
                "kvm.report_ignored_msrs=0"
                "loglevel=0"
                "modprobe.blacklist=wacom,hid_uclogic"
                "nowatchdog"
                ;; preempt=lazy 与 threadirqs 配合 @audio 实时优先级，减少 XRUN
                "preempt=lazy"
                "quiet"
                "threadirqs"
                ;; zswap 用 zstd 压缩池，上限 35%
                "zswap.compressor=zstd"
                "zswap.enabled=1"
                "zswap.max_pool_percent=35") %default-kernel-arguments))

;; 可加载模块
;; v4l2loopback 供 OBS 虚拟摄像头，kvmfr 供 Looking Glass 共享内存
(define %system-kernel-loadable-modules
  (list v4l2loopback-linux-module kvmfr-linux-module))

;; sysctl 调优
;; 桌面高并发与低延迟调优，键值按下方各项注释取舍
(define %system-sysctl-services
  (list (simple-service 'extend-sysctl sysctl-service-type
                        '(("fs.inotify.max_user_instances" . "1024")
                          ;; 放宽 inotify 上限，Electron 每进程多实例，默认 128 易占满致 EMFILE
                          ("fs.inotify.max_user_watches" . "524288")
                          ("fs.file-max" . "2097152")
                          ("fs.nr_open" . "2097152")

                          ("vm.compaction_proactiveness" . "0")
                          ("vm.dirty_writeback_centisecs" . "1500")
                          ;; max_map_count 满足 Wine/Proton
                          ("vm.max_map_count" . "2147483642")
                          ;; page-cluster=0 契合 zswap 单页读写
                          ("vm.page-cluster" . "0")
                          ("vm.page_lock_unfairness" . "1")
                          ("vm.stat_interval" . "120")
                          ("vm.vfs_cache_pressure" . "50")
                          ("vm.watermark_scale_factor" . "125")

                          ;; BBR 加 fq 与放大 TCP 缓冲，跑满高 BDP 链路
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
                          ;; sysrq 必须走 sysctl，写成内核命令行内核不认；不可写已移除的键，否则 sysctl --load 非零致开机服务失败
                          ("kernel.sysrq" . "1")))))
