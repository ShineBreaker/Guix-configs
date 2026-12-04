;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; modules/system/substitutes.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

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

(define %system-substitute-services
  (list (simple-service 'guix-moe-substitutes guix-service-type
                           (guix-extension
                            (substitute-urls '("https://cache-cdn.guix.moe"))
                            (authorized-keys
                             (list (plain-file "guix-moe.pub"
                                               "(public-key (ecc (curve Ed25519) (q #552F670D5005D7EB6ACF05284A1066E52156B51D75DE3EBD3030CD046675D543#)))")))))
     
           (simple-service 'nonguix-substitutes guix-service-type
                           (guix-extension
                            (substitute-urls '("https://nonguix-proxy.ditigal.xyz"))
                            (authorized-keys
                             (list (plain-file "nonguix.pub"
                                               "(public-key (ecc (curve Ed25519) (q #C1FD53E5D4CE971933EC50C9F307AE2171A2D3B52C804642A7A35F84F3A4EA98#)))")))))
     
           (simple-service 'sjtug-substitutes guix-service-type
                           (guix-extension
                            (substitute-urls '("https://mirror.sjtu.edu.cn/guix"
                                               "https://mirrors.sjtug.sjtu.edu.cn/guix-bordeaux"))
                            (authorized-keys '())))))

(define (%system-guix-configuration config)
  (guix-configuration (inherit config)
                                                                     (channels guix-channels)
                                                                     (guix (guix-for-channels guix-channels))
                                                                     (extra-options
                                                                      (list (string-append "--cores="
                                                                                           (number->string
                                                                                            (machine-required 'cpu-cores)))
                                                                            (string-append "--max-jobs="
                                                                                           (number->string
                                                                                            (machine-required 'guix-max-jobs)))
                                                                            "--gc-keep-outputs=no"))
                                                                     ;; 首次装机（age 私钥未就位、mihomo 未起）
                                                                     ;; 时档案里置 #f，否则 substitute 全部下载失败。
                                                                     (http-proxy (machine-ref 'guix-http-proxy))
                                                                     (discover? #f)
                                                                     (tmpdir "/var/tmp")))
