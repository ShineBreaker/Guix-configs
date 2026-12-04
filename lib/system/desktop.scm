;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/desktop.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu services desktop)
             (gnu services networking)
             (gnu system pam)
             (guix gexp)
             (jeans packages hardware)
             (jeans services tools)
             (rosenthal services base)
             (rosenthal services games)
             (gnu services dbus)
             (gnu services xorg)
             (gnu services base))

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
