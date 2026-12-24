;;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;;
;;; SPDX-License-Identifier: MIT

;; information.scm — 机器身份与磁盘拓扑（当前生效值）
;;;
;;; 职责划分见 machines.scm 头部：本文件保存用户名、解锁名、子卷表与挂载参数。
;;; 分区 UUID、卷标、挂载布局（data-root/data-dirs/repo-path）属于机器事实，
;;; 在 machines/<id>.scm 的档案里，消费点走 (machine-required '<key>)。
;;; 这里的 %luks-uuid / %luks-mapper / %btrfs-subvolumes 被
;;; tools/rescue-chroot.sh、tools/provision-check.sh 与 tools/linux-setup 以
;;; 文本正则解析，必须保持字面 define，不得改为函数求值。


(use-modules (guix channels))

;; 用户名
;; 主用户账户名
(define username
  "brokenshine")

;; 频道锁
;; 内联 channel.lock 的频道列表
(define guix-channels
  (include "./channel.lock"))

;; LUKS 分区
;; LUKS2 分区 UUID，本机为 /dev/nvme0n1p2；分区与卷标等硬件事实在 machines/<id>.scm
(define %luks-uuid
  "327f2e02-1e4f-48b2-87f0-797c481850c9")

;; 解锁名
;; 解锁后 Btrfs 位于 /dev/mapper/<解锁名>
(define %luks-mapper
  "root")

;; Btrfs 挂载选项
;; zstd:1 压缩与异步 discard，挂载时与子卷选项合并
(define %btrfs-mount-opts
  "compress=zstd:1,discard=async")

;; 数据子卷
;; 同一块 NVMe 上的共享数据子卷（单块 NVMe，无第二块盘）
(define %btrfs-subvol-data
  "DATA/Share")

;; 子卷表
;; 与机器无关的 Btrfs 子卷到挂载点映射
(define %btrfs-subvolumes
  '(("SYSTEM/Guix/@boot" "/boot")
    ("SYSTEM/Guix/@data" "/var/lib")
    ("SYSTEM/Guix/@gnu" "/gnu")

    ("SYSTEM/Guix/@persist/cache/root" "/root/.cache")
    ("SYSTEM/Guix/@persist/cache/var" "/var/cache")
    ("SYSTEM/Guix/@persist/db" "/var/db")
    ("SYSTEM/Guix/@persist/guix" "/var/guix")
    ("SYSTEM/Guix/@persist/log" "/var/log")
    ("SYSTEM/Guix/@persist/tmp" "/var/tmp")
    ("SYSTEM/Guix/@tmp" "/tmp")

    ("SYSTEM/Guix/@etc/guix" "/etc/guix")
    ("SYSTEM/Guix/@etc/libvirt" "/etc/libvirt")
    ("SYSTEM/Guix/@etc/NetworkManager" "/etc/NetworkManager")
    ("SYSTEM/Guix/@etc/ssh" "/etc/ssh")

    ("DATA/Flatpak" "/var/lib/flatpak")
    ("DATA/Home/Guix" "/home")
    ("DATA/LibVirt" "/var/lib/libvirt")))
