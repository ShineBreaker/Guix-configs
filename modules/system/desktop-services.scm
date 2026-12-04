;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; modules/system/desktop-services.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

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

(define %system-desktop-modifications
  (modify-services %desktop-services
                              (delete console-font-service-type)
                              (elogind-service-type config =>
                                                    (elogind-configuration
                                                     (inherit config)
                                                     (hibernate-mode '(shutdown))
                                                     (handle-lid-switch-external-power 'lock)
                                                     (handle-lid-switch-docked 'ignore)
                                                     (handle-power-key 'lock)
                                                     (handle-suspend-key 'ignore)
                                                     (handle-hibernate-key 'ignore)))
                              (delete gdm-service-type)
                              (guix-service-type config => (%system-guix-configuration config))
                              (delete mingetty-service-type)
                              (ntp-service-type config =>
                                                (ntp-configuration
                                                 (inherit config)
                                                 (servers
                                                  (list (ntp-server (type 'pool)
                                                                    (address "cn.pool.ntp.org")
                                                                    (options '("iburst")))
                                                        (ntp-server (type 'server)
                                                                    (address "ntp.aliyun.com")
                                                                    (options '("iburst")))
                                                        (ntp-server (type 'server)
                                                                    (address "ntp.ntsc.ac.cn")
                                                                    (options '("iburst")))))))
                              (delete screen-locker-service-type)))

(define %system-block-qq-hosts
  (list (simple-service 'block-qq-update hosts-service-type
                              (list (host "127.0.0.1" "qqpatch.gtimg.cn")))))

(define %system-fingerprint-pam
  (list (simple-service 'fingerprint-pam pam-root-service-type
                              (list (pam-extension
                                     (transformer
                                      (lambda (pam)
                                        (let ([fprint-entry
                                               (pam-entry
                                                (control "sufficient")
                                                (module (file-append
                                                         fprintd-next
                                                         "/lib/security/pam_fprintd.so")))])
                                          (if (member (pam-service-name pam)
                                                      '("greetd" "login" "polkit-1"))
                                              (pam-service
                                               (inherit pam)
                                               (auth (cons fprint-entry
                                                           (pam-service-auth pam))))
                                              pam)))))))))

(define %system-gamemode-service
  (list (service gamemode-service-type)))

(define %system-gvfs-service
  (list (service gvfs-service-type)))

(define %system-greetd-service
  (list (service greetd-service-type
                       (greetd-configuration
                        (greeter-supplementary-groups '("video" "audio"))
                        (terminals
                         (list (greetd-terminal-configuration
                                (terminal-vt "7")
                                (terminal-switch #t)
                                (default-session-command
                                  (greetd-tuigreet-session))
                                (initial-session-user username)
                                (initial-session-command "dbus-run-session niri --session"))))))))

(define %system-hibernate-polkit
  (list (simple-service 'hibernate-polkit polkit-service-type
                              (list (file-union
                                     "polkit-hibernate-rules"
                                     `(("share/polkit-1/rules.d/50-hibernate.rules"
                                        ,(local-file "../../tmp/50-hibernate.rules"))))))))

(define %system-sunshine-service
  (list (service sunshine-service-type)))
