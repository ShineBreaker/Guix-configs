;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; modules/system/users.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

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

(define %system-users
  (cons* (user-account
                  (inherit %root-account)
                  (password #f)
                  (shell (file-append fish "/bin/fish")))
                 (user-account
                  (name username)
                  (group "users")
                  ;; /etc 在 tmpfs 根上，shadow 每次开机重建，#f 即锁定标记；
                  ;; 实际密码由 root-services 的 user-password 服务在每次启动时
                  ;; 从 /var/lib/accounts/<username>.password-hash 注入（fail-closed）。
                  (password #f)
                  (supplementary-groups '("adbusers"
                                          "audio"
                                          "cgroup"
                                          "gamemode"
                                          "input"
                                          "kvm"
                                          "libvirt"
                                          "netdev"
                                          "video"
                                          "wheel"))
                  (shell (file-append fish "/bin/fish")))
                 %base-user-accounts))

(define %system-pam-limits
  (list (service pam-limits-service-type
                    (list (pam-limits-entry "@audio"
                                            'both
                                            'rtprio 90)
                          (pam-limits-entry "@audio"
                                            'both
                                            'memlock
                                            'unlimited)
                          (pam-limits-entry "*"
                                            'both
                                            'nofile 1048576)))))

(define %system-oo7-pam
  (list (simple-service 'oo7-pam pam-root-service-type
                              (list (pam-extension
                                     (transformer
                                      (lambda (pam)
                                        (let ([oo7-module (file-append oo7 "/lib/security/pam_oo7.so")])
                                          (cond
                                           ((member (pam-service-name pam) '("greetd" "login"))
                                            (pam-service
                                             (inherit pam)
                                             (auth (append (pam-service-auth pam)
                                                           (list (pam-entry
                                                                  (control "optional")
                                                                  (module oo7-module)))))
                                             (session (append (pam-service-session pam)
                                                              (list (pam-entry
                                                                     (control "optional")
                                                                     (module oo7-module)
                                                                     (arguments '("auto_start"))))))))
                                           ((member (pam-service-name pam) '("passwd"))
                                            (pam-service
                                             (inherit pam)
                                             (password (append (pam-service-password pam)
                                                               (list (pam-entry
                                                                      (control "optional")
                                                                      (module oo7-module)))))))
                                           (else pam))))))))))
