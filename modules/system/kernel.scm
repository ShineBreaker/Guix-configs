;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; modules/system/kernel.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (bluebox packages blue)

             (gnu)
             (gnu home)
             (gnu home services)
             (gnu home services desktop)
             (gnu home services dotfiles)
             (gnu home services fontutils)
             (gnu home services gnupg)
             (gnu home services niri)
             (gnu home services shells)
             (gnu home services shepherd)
             (gnu home services sound)
             (gnu home services syncthing)
             (gnu home services xdg)
             (gnu packages admin)
             (gnu packages bash)
             (gnu packages freedesktop)
             (gnu packages guile)
             (gnu packages image)
             (gnu packages package-management)
             (gnu packages version-control)
             ((gnu packages power) #:hide (tuned))
             (gnu packages rust-apps)
             ((gnu packages video) #:select (kvmfr-linux-module))
             (gnu services)
             (gnu services linux)
             ((gnu services desktop) #:select (kanata-service-type kanata-configuration))
             (gnu services networking)
             (gnu services shepherd)
             (gnu system accounts)
             (gnu system nss)
             (gnu system pam)

             (guix channels)
             (guix download)
             (guix gexp)
             (guix git-download)
             (guix modules)
             (guix packages)
             (guix utils)

             (ice-9 match)

             (jeans home services desktop)
             (jeans home services emacs-xyz)
             (jeans home services hardware)
             (jeans home services telemetry)
             (jeans home services tools)
             (jeans packages android)
             (jeans packages desktop)
             (jeans packages emacs-xyz)
             (jeans packages hardware)
             (jeans packages java)
             (jeans services android)
             (jeans services hardware)
             (jeans services nix-ld)
             (jeans services tools)

             (nosd home services desktop)

             (nongnu packages firmware)
             (nongnu packages linux)
             (nongnu system linux-initrd)

             (rosenthal bootloader limine)
             (rosenthal home services desktop)
             (rosenthal packages networking)
             (rosenthal packages wm)
             (rosenthal services base)
             (rosenthal services desktop)
             (rosenthal services games)
             (rosenthal services networking)
             (rosenthal services shellutils)
             (rosenthal utils file)
             (rosenthal utils packages)

             (srfi srfi-1))

(use-package-modules android
                     base
                     commencement
                     compression
                     cups
                     fcitx5
                     firmware
                     freedesktop
                     games
                     gl
                     glib
                     gnome
                     gnupg
                     gnustep
                     golang-crypto
                     gstreamer
                     hardware
                     java
                     kde-internet
                     linux
                     multiprecision
                     nss
                     package-management
                     polkit
                     rust-apps
                     shells
                     tls
                     video
                     webkit
                     window-management
                     xdisorg)

(use-service-modules authentication
                     containers
                     databases
                     dbus
                     desktop
                     dns
                     guix
                     linux
                     pam-mount
                     pm
                     shepherd
                     sound
                     ssh
                     sysctl
                     virtualization
                     xorg)

(use-modules ((nongnu packages game-client) #:select (steam)))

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
