;;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;;
;;; SPDX-License-Identifier: MIT

;; information.scm — 机器身份与磁盘拓扑（当前生效值）
;;;
;;; 职责划分见 machines.scm 头部：本文件保存用户名、解锁名、子卷表与挂载参数。
;;; 分区 UUID 与卷标属于机器硬件事实，已迁入 machines/<id>.scm 的档案。
;;; 这里的 %luks-uuid / %luks-mapper / %btrfs-subvolumes / %repo-in-data 被
;;; tools/rescue-chroot.sh、tools/provision-check.sh 与 tools/linux-setup 以
;;; 文本正则解析，必须保持字面 define，不得改为函数求值。

;; 单独 load 本文件时（不经 config.org 的 modules 块）补上档案定义。
(unless (defined? 'machine-ref)
  (load (string-append (dirname (current-filename)) "/machines.scm")))

(use-modules (guix channels))

(define username "brokenshine")

(define guix-channels
  (include "./channel.lock"))

(define %data-dirs
  '("Desktop"
    "Documents"
    "Downloads"
    "Games"
    "Music"
    "Pictures"
    "Programs"
    "Projects"
    "Public"
    "Templates"
    "Videos"))

;; --- 磁盘拓扑（解锁名 / 子卷表 / 挂载参数）---
;; 分区 UUID 与卷标是这台机器的硬件事实，在 machines/<id>.scm 的档案里
;; （esp-uuid / swap-uuid / btrfs-label / btrfs-uuid），消费点走
;; (machine-required '<key>)。这里只留与机器无关的拓扑：解锁名、子卷表、
;; 挂载参数与仓库路径。
(define %luks-uuid "327f2e02-1e4f-48b2-87f0-797c481850c9") ; LUKS2 分区（本机: /dev/nvme0n1p2）
(define %luks-mapper "root") ; 解锁名，解锁后 Btrfs 位于 /dev/mapper/<解锁名>

(define %btrfs-mount-opts "compress=zstd:3") ; 与系统日常挂载一致的 Btrfs 选项
(define %repo-in-data "/data/Projects/dotfiles/guix/Guix-configs") ; 配置仓库物理路径（Projects 在 %data-dirs）

(define %btrfs-subvol-data "DATA/Share")

(define %btrfs-subvolumes
  '(("SYSTEM/Guix/@boot"                   "/boot")
    ("SYSTEM/Guix/@data"                   "/var/lib")
    ("SYSTEM/Guix/@gnu"                    "/gnu")

    ("SYSTEM/Guix/@persist/cache/root"     "/root/.cache")
    ("SYSTEM/Guix/@persist/cache/var"      "/var/cache")
    ("SYSTEM/Guix/@persist/db"             "/var/db")
    ("SYSTEM/Guix/@persist/guix"           "/var/guix")
    ("SYSTEM/Guix/@persist/log"            "/var/log")
    ("SYSTEM/Guix/@persist/tmp"            "/var/tmp")
    ("SYSTEM/Guix/@tmp"                     "/tmp")

    ("SYSTEM/Guix/@etc/guix"               "/etc/guix")
    ("SYSTEM/Guix/@etc/libvirt"            "/etc/libvirt")
    ("SYSTEM/Guix/@etc/NetworkManager"     "/etc/NetworkManager")
    ("SYSTEM/Guix/@etc/ssh"                "/etc/ssh")

    ("DATA/Flatpak"                        "/var/lib/flatpak")
    ("DATA/Home/Guix"                      "/home")
    ("DATA/LibVirt"                        "/var/lib/libvirt")))
