;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT

;; 系统装配根：`guix system` 的唯一入口。手写不做生成器（S8 裁决）。
;; load 顺序按依赖分层：机器层 → 内核包 → 系统层 → home 半边。
;; 新增文件的归位规则：机器查询与档案放第一层；系统域文件放系统层（按依赖，
;; 同层内与现有顺序相邻即可）；home 层文件一律放进 home.scm，config.scm 不再
;; 知道 home 层有哪些文件。

;; 机器层：%machine 档案、machine-ref/machine-required 访问器与身份字面量，
;; 必须是纯 Guile（在下面的 use-modules 之前 load）。
(load "machines.scm")
(load "source/information.scm")

(use-modules (gnu services guix))

;; 内核包定义（系统层，唯一一份 linux-cachyos 与裁剪清单引用）。
(load "lib/shared/linux-cachyos.scm")

;; 系统层：文件系统与基础字段先行，其余按域；顺序即求值顺序。
(load "lib/system/file-systems.scm")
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

;; home 半边：home.scm 自带 home 层 load 链，这里只加载它，与 `guix home` 共用。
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
