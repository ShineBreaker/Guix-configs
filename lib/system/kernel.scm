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

(define %system-initrd
  (if (eq? (machine-ref 'microcode) 'none)
               '()
               microcode-initrd))

(define %system-firmware
  (list bluez-firmware linux-firmware ovmf-x86-64 sof-firmware))

(define %system-kernel
  linux-cachyos)

(define %system-kernel-arguments
  (append (list (string-append "resume=" %swap-uuid))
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

(define %system-kernel-loadable-modules
  (list v4l2loopback-linux-module
                                  kvmfr-linux-module))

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
