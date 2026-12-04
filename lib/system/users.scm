;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/users.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (guix gexp)
             (gnu system pam)
             (jeans packages desktop)
             (gnu packages shells)
             (gnu services base))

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
