;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/file-systems.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (ice-9 match)
             (gnu system file-systems)
             (gnu system mapped-devices))

(define %mapped-devices-config
  (list (mapped-device
          (source (uuid %luks-uuid))
          (target %luks-mapper)
          (type luks-device-mapping))))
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
(define %persist-filesystem
  (map (match-lambda
         ((subvol mount-point)
          (file-system
            (device (file-system-label (machine-required 'btrfs-label)))
            (mount-point mount-point)
            (type "btrfs")
            (dependencies %mapped-devices-config)
            (options (string-append "subvol=" subvol "," %btrfs-mount-opts))
            (create-mount-point? #t)
            (needed-for-boot? (not (string=? mount-point "/tmp")))
            (check? (string=? mount-point "/gnu"))))) %btrfs-subvolumes))
(define %data-filesystem
  (file-system
    (device (file-system-label (machine-required 'btrfs-label)))
    (mount-point (machine-required 'data-root))
    (type "btrfs")
    (dependencies %mapped-devices-config)
    (options (string-append "subvol=" %btrfs-subvol-data "," %btrfs-mount-opts))
    (create-mount-point? #t)))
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
(define %efi-filesystem
  (file-system
    (device (uuid (machine-required 'esp-uuid)
                  'fat))
    (mount-point "/efi")
    (type "vfat")
    (create-mount-point? #t)))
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
(define %file-systems-config
  (append %bind-mounts
          %persist-filesystem
          %tmpfs
          (list %data-filesystem %efi-filesystem)
          %base-file-systems
          (list %v1-freezer-filesystem)))
(define %swap-devices
  (list (swap-space
          (target (uuid (machine-required 'swap-uuid))))))