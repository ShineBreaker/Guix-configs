;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; 内核、启动模块与 sysctl 调优

(use-modules (guix packages)
             (gnu packages video)
             (nongnu packages firmware)
             (nongnu packages linux)
             (nongnu system linux-initrd)
             (gnu packages firmware)
             (gnu packages linux)
             (gnu services sysctl)
             (srfi srfi-1))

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

;; 启动模块
;; initrd 只载入真实 =m 的存储/解密/输入与外接 USB 模块，内建驱动不列入
(define %system-initrd-modules
  (list "nvme"
        "dm-crypt"
        "aesni-intel"
        "usbhid"
        "hid-generic"
        "usb-storage"
        "uas"
        "nls_iso8859-1"))

;; 系统内核
;; 定制 CachyOS 内核，并把本机 initrd 模块白名单挂到包属性 base-initrd-modules。
(define %system-kernel
  (package
    (inherit linux-cachyos)
    (properties
      (acons 'base-initrd-modules
             `(("x86_64-linux" . ,%system-initrd-modules))
             (filter (lambda (pair)
                       (not (eq? (car pair) 'base-initrd-modules)))
                     (package-properties linux-cachyos))))))

;; 内核参数
;; 启动参数；平台相关项读机器档案，默认项由 %default-kernel-arguments 提供
(define %system-kernel-arguments
  ;; resume= 传裸 UUID，带 UUID= 前缀时 initrd 不匹配，会退化为按卷标查找并空等约 20 秒
  (append (list (string-append "resume="
                               (machine-required 'swap-uuid)))
          ;; 平台相关参数（kvm_intel.*、snd-intel-dspcfg.*、module_blacklist=xe）读自机器档案
          (machine-required 'kernel-hardware-arguments)
          (list "kvm.ignore_msrs=1"
                "kvm.report_ignored_msrs=0"
                "loglevel=3"
                "nowatchdog"
                ;; threadirqs 配合 @audio 实时优先级，减少 XRUN
                "threadirqs"
                ;; zswap 压缩池上限 35%，默认启用与压缩算法由内核配置承担
                "zswap.max_pool_percent=35") %default-kernel-arguments))

;; 可加载模块
;; v4l2loopback 供 OBS 虚拟摄像头，随内核构建外部模块
(define %system-kernel-loadable-modules
  (list v4l2loopback-linux-module))

;; sysctl 调优
;; 桌面高并发与低延迟调优，键值按下方各项注释取舍
(define %system-sysctl-services
  (list (simple-service 'extend-sysctl sysctl-service-type
                        '(("fs.inotify.max_user_instances" . "1024")
                          ;; 放宽 inotify 上限，Electron 每进程多实例，默认 128 易占满致 EMFILE
                          ("fs.inotify.max_user_watches" . "524288")
                          ("fs.file-max" . "2097152")
                          ("fs.nr_open" . "2097152")

                          ("vm.swappiness" . "10")
                          ("vm.vfs_cache_pressure" . "100")
                          ("vm.watermark_scale_factor" . "10")
                          ("vm.stat_interval" . "1")
                          ("vm.compaction_proactiveness" . "0")
                          ("vm.dirty_writeback_centisecs" . "1500")
                          ;; max_map_count 满足 Wine/Proton
                          ("vm.max_map_count" . "2147483642")
                          ;; page-cluster=0 契合 zswap 单页读写
                          ("vm.page-cluster" . "0")
                          ("vm.page_lock_unfairness" . "1")

                          ;; BBR3 加 fq 与放大 TCP 缓冲，跑满高 BDP 链路
                          ("net.core.default_qdisc" . "fq")
                          ("net.core.netdev_budget" . "600")
                          ("net.core.netdev_budget_usecs" . "8000")
                          ("net.core.netdev_max_backlog" . "5000")
                          ("net.core.rmem_default" . "524288")
                          ("net.core.rmem_max" . "16777216")
                          ("net.core.wmem_default" . "524288")
                          ("net.core.wmem_max" . "16777216")
                          ("net.ipv4.conf.all.send_redirects" . "0")
                          ("net.ipv4.ip_forward" . "1")
                          ("net.ipv4.tcp_congestion_control" . "bbr3")
                          ("net.ipv4.tcp_ecn" . "2")
                          ("net.ipv4.tcp_fastopen" . "3")
                          ("net.ipv4.tcp_mtu_probing" . "1")
                          ("net.ipv4.tcp_notsent_lowat" . "16384")
                          ("net.ipv4.tcp_rmem" . "4096 131072 16777216")
                          ;; 关闭空闲后慢启动，保持长连接吞吐
                          ("net.ipv4.tcp_slow_start_after_idle" . "0")
                          ("net.ipv4.tcp_wmem" . "4096 65536 16777216")
                          ("net.ipv6.conf.all.forwarding" . "1")

                          ("kernel.numa_balancing" . "0")
                          ("kernel.sched_autogroup_enabled" . "1")
                          ;; sysrq 必须走 sysctl，写成内核命令行内核不认；不可写已移除的键，否则 sysctl --load 非零致开机服务失败
                          ("kernel.sysrq" . "1")))))
