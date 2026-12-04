;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT

;; 入口：纯 Scheme 模块布局（migration/pure-scheme）。
;; 纯数据与纯过程在 modules/ 下，(load …) 按 plan.md §2.4 的顺序。

(load "modules/machines.scm")
(load "source/information.scm")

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


(load "source/files/kernel/linux-cachyos.scm")
(use-modules ((nongnu packages game-client) #:select (steam)))

(load "modules/system/file-systems.scm")
(load "modules/lib/helpers.scm")
(load "modules/packages/custom.scm")
(load "modules/system/base.scm")
(load "modules/packages/system.scm")
(load "modules/system/kernel.scm")
(load "modules/system/boot.scm")
(load "modules/system/users.scm")
(load "modules/system/substitutes.scm")
(load "modules/system/networking.scm")
(load "modules/system/virtualization.scm")
(load "modules/system/hardware.scm")
(load "modules/system/base-services.scm")
(load "modules/system/fs-services.scm")
(load "modules/system/desktop-services.scm")
(load "modules/packages/home-desktop.scm")
(load "modules/packages/home-terminal.scm")
(load "modules/packages/home-devtools.scm")
(load "modules/packages/home-user.scm")
(load "modules/home/default-apps.scm")
(load "modules/home/desktop-services.scm")
(load "modules/home/services.scm")
(load "modules/home/environment.scm")
(load "modules/home/fonts.scm")
(load "modules/home/dotfiles.scm")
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
