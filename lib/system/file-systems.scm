;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/file-systems.scm — 磁盘、挂载与交换设备装配。

(use-modules (ice-9 match)
             (gnu system file-systems)
             (gnu system mapped-devices)
             (jeans services secure-boot))

;; LUKS 映射设备
;; 把加密分区映射为 Btrfs 底层设备
(define %mapped-devices-config
  (list (mapped-device
          (source (uuid %luks-uuid))
          (target %luks-mapper)
          (type clevis-luks-device-mapping)
          (arguments '(#:allow-discards? #t
                       #:extra-options ("--perf-no_read_workqueue"
                                        "--perf-no_write_workqueue"))))))

;; tmpfs 文件系统
;; 根目录与 /var/lock 使用内存文件系统
(define %tmpfs
  (list (file-system
          (mount-point "/")
          (device "tmpfs")
          (type "tmpfs")
          (flags '(no-atime))
          (options "mode=0755,nr_inodes=1m,size=10%")
          (needed-for-boot? #t)
          (check? #f))
        (file-system
          (device "tmpfs")
          (mount-point "/var/lock")
          (type "tmpfs")
          (flags '(no-suid no-dev strict-atime))
          (options "mode=1777,nr_inodes=100k,size=1%")
          (needed-for-boot? #t)
          (create-mount-point? #t)
          (check? #f))))

;; 持久化子卷
;; 按子卷清单挂载 Btrfs 持久化目录
(define %persist-filesystem
  (map (match-lambda
         ((subvol mount-point)
          (file-system
            (device (file-system-label (machine-required 'btrfs-label)))
            (mount-point mount-point)
            (type "btrfs")
            (dependencies %mapped-devices-config)
            (options (string-append "subvol=" subvol "," %btrfs-mount-opts))
            (flags '(no-atime))
            (create-mount-point? #t)
            (needed-for-boot? (not (string=? mount-point "/tmp")))
            (check? (string=? mount-point "/gnu"))))) %btrfs-subvolumes))

;; 数据子卷
;; 挂载数据根目录的 Btrfs 子卷
(define %data-filesystem
  (file-system
    (device (file-system-label (machine-required 'btrfs-label)))
    (mount-point (machine-required 'data-root))
    (type "btrfs")
    (dependencies %mapped-devices-config)
    (options (string-append "subvol=" %btrfs-subvol-data "," %btrfs-mount-opts))
    (flags '(no-atime))
    (create-mount-point? #t)))

;; 数据目录绑定
;; 把数据目录绑定到用户主目录下
(define %bind-mounts
  (map (lambda (dirs)
         (file-system
           (mount-point (string-append "/home/" username "/" dirs))
           (device (string-append (machine-required 'data-root) "/" dirs))
           (type "none")
           (flags '(bind-mount))
           (options "x-gvfs-hide")
           (dependencies (list %data-filesystem))
           (create-mount-point? #t)))
       (machine-required 'data-dirs)))

;; EFI 分区
;; 挂载 ESP 到 /efi
(define %efi-filesystem
  (file-system
    (device (uuid (machine-required 'esp-uuid)
                  'fat))
    (mount-point "/efi")
    (type "vfat")
    (create-mount-point? #t)))

;; v1 冻结器挂载
;; 挂载 freezer 控制器，失败不阻塞启动
(define %v1-freezer-filesystem
  (file-system
    (device "cgroup")
    (mount-point "/sys/fs/cgroup/freezer")
    (type "cgroup")
    (options "freezer")
    (check? #f)
    (mount-may-fail? #t)
    (shepherd-requirements '(file-system-/sys/fs/cgroup))
    (create-mount-point? #t)))

;; 文件系统总表
;; 汇总全部挂载点
(define %file-systems-config
  (append %bind-mounts
          %persist-filesystem
          %tmpfs
          (list %data-filesystem %efi-filesystem)
          %base-file-systems
          (list %v1-freezer-filesystem)))

;; 交换设备
;; 按 UUID 指定交换分区
(define %swap-devices
  (list (swap-space
          (target (uuid (machine-required 'swap-uuid))))))
