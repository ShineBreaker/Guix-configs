;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; modules/system/file-systems.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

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
           (device (file-system-label %btrfs-label))
           (mount-point mount-point)
           (type "btrfs")
           (dependencies %mapped-devices-config)
           (options (string-append "subvol=" subvol "," %btrfs-mount-opts))
           (create-mount-point? #t)
           (needed-for-boot? (not (string=? mount-point "/tmp")))
           (check? (string=? mount-point "/gnu"))))) %btrfs-subvolumes))
(define %data-filesystem
  (file-system
   (device (file-system-label %btrfs-label))
   (mount-point "/data")
   (type "btrfs")
   (dependencies %mapped-devices-config)
   (options (string-append "subvol=" %btrfs-subvol-data "," %btrfs-mount-opts))
   (create-mount-point? #t)))
(define %bind-mounts
  (map (lambda (dirs)
         (file-system
          (mount-point (string-append "/home/" username "/" dirs))
          (device (string-append "/data/" dirs))
          (type "none")
          (flags '(bind-mount))
          (options "x-gvfs-hide")
          (dependencies (list %data-filesystem))
          (create-mount-point? #t))) %data-dirs))
(define %efi-filesystem
  (file-system
   (device (uuid %esp-uuid 'fat))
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
  (append %bind-mounts %persist-filesystem %tmpfs
          (list %data-filesystem %efi-filesystem)
          %base-file-systems
          (list %v1-freezer-filesystem)))
(define %swap-devices
  (list (swap-space
         (target (uuid %swap-uuid)))))