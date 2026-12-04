;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT

;; 入口：纯 Scheme 模块布局（migration/pure-scheme）。
;; 纯数据与纯过程在 lib/ 与 packages/ 下，(load …) 按依赖顺序排列。

(load "machines.scm")
(load "source/information.scm")

(use-modules (gnu services guix))

(load "lib/shared/linux-cachyos.scm")

(load "lib/system/file-systems.scm")
(load "lib/shared/packages.scm")
(load "packages/home-custom.scm")
(load "lib/system/base.scm")
(load "packages/system.scm")
(load "lib/system/kernel.scm")
(load "lib/system/boot.scm")
(load "lib/system/users.scm")
(load "lib/system/substitutes.scm")
(load "lib/system/networking.scm")
(load "lib/system/virtualization.scm")
(load "lib/system/hardware.scm")
(load "lib/system/services.scm")
(load "lib/system/fs-services.scm")
(load "lib/system/desktop.scm")
(load "packages/home-desktop.scm")
(load "packages/home-terminal.scm")
(load "packages/home-devtools.scm")
(load "packages/home-user.scm")
(load "lib/home/default-apps.scm")
(load "lib/home/desktop.scm")
(load "lib/home/services.scm")
(load "lib/home/environment.scm")
(load "lib/home/fonts.scm")
(load "lib/home/dotfiles.scm")
(load "home.scm")

(define %system-home-service
  (list (service guix-home-service-type
                    (list (list username %home)))))

(define %system
  (operating-system
   (initrd %system-initrd)
   (firmware %system-firmware)
   (kernel %system-kernel)
   (kernel-arguments %system-kernel-arguments)
   (kernel-loadable-modules %system-kernel-loadable-modules)
   (timezone %timezone)
   (host-name %host-name)
   (locale %locale)
   (users %system-users)
   (bootloader %system-bootloader)
   (mapped-devices %mapped-devices-config)
   (file-systems %file-systems-config)
   (swap-devices %swap-devices)
   (packages %system-packages)
   (services
    (append
     %system-console-services
     %system-base-daemons
     %system-nix-ld-service
     %system-substitute-services
     %system-udev-services
     %system-tuned-service
     %system-ppd-switch-service
     %system-usb-autosuspend-udev
     %system-networking-services
     %system-dnsmasq-service
     %system-virtualization-services
     %system-static-networking
     %system-virtlog-service
     %system-waydroid-services
     %system-kernel-modules-services
     %system-sysctl-services
     %system-pam-limits
     %system-machine-id-service
     %system-fs-services
     %system-xdg-dirs-service
     %system-trash-utab-service
     %system-kanata-service
     %system-desktop-modifications
     %system-block-qq-hosts
     %system-bluetooth-service
     %system-earlyoom-service
     %system-fingerprint-pam
     %system-fingerprint-udev
     %system-fprintd-service
     %system-gamemode-service
     %system-gvfs-service
     %system-oo7-pam
     %system-greetd-service
     %system-hibernate-polkit
     %system-mysql-service
     %system-opentabletdriver-service
     %system-rtkit-service
     %system-sunshine-service
     %system-thermald-service
     %system-udisks-service
     %system-home-service
     ))
   (name-service-switch %name-service-switch)))

%system
