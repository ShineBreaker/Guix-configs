;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; 系统账户与 PAM 限额配置

(use-modules (guix gexp)
             (gnu system pam)
             (jeans packages desktop)
             (gnu packages shells)
             (gnu services base))

;; 系统账户
;; root 与主力用户均使用 fish；密码以 #f 锁定，真实哈希启动时注入。
(define %system-users
  (cons* (user-account
           (inherit %root-account)
           (password #f)
           (shell (file-append fish "/bin/fish")))
         (user-account
           (name username)
           (group "users")
           ;; /etc 在 tmpfs 根上，#f 即锁定标记；真实密码开机时从 /var/lib/accounts/<user>.password-hash 经 chpasswd -e 注入（fail-closed）
           (password #f)
           (supplementary-groups '("adbusers" "audio"
                                   "cgroup"
                                   "gamemode"
                                   "input"
                                   "kvm"
                                   "libvirt"
                                   "netdev"
                                   "video"
                                   "wheel"))
           (shell (file-append fish "/bin/fish"))) %base-user-accounts))

;; 安全服务
;; 用来放置各种与系统安全相关的服务选项
(define %system-security-services
  (list
   ;; @audio 组拿 rtprio 90、nice -15 与无限 memlock 供实时音频；单进程 nofile 提到 1048576 防耗尽句柄
   (service pam-limits-service-type
            (list (pam-limits-entry "@audio"
                                    'both
                                    'rtprio 90)
                  (pam-limits-entry "@audio"
                                    'both
                                    'nice -15)
                  (pam-limits-entry "@audio"
                                    'both
                                    'memlock
                                    'unlimited)
                  (pam-limits-entry "*"
                                    'both
                                    'nofile 1048576)))
   ;; pam_oo7.so 挂进 greetd/login 的 auth/session 链（带 auto_start 等 120s）与 passwd 链同步重加密；无 PAM 密码的自动登录由 oo7-daemon Shepherd 服务经 secrets 解锁
   (simple-service 'oo7-pam pam-root-service-type
                   (list (pam-extension (transformer (lambda (pam)
                                                       (let ([oo7-module (file-append
                                                                          oo7
                                                                          "/lib/security/pam_oo7.so")])
                                                         (cond
                                                           ((member (pam-service-name
                                                                     pam)
                                                                    '("greetd"
                                                                      "login"))
                                                            (pam-service (inherit
                                                                          pam)
                                                                         (auth
                                                                          (append
                                                                           (pam-service-auth
                                                                            pam)
                                                                           (list
                                                                            (pam-entry
                                                                             (control
                                                                              "optional")
                                                                             (module
                                                                              oo7-module)))))
                                                                         (session
                                                                          (append
                                                                           (pam-service-session
                                                                            pam)
                                                                           (list
                                                                            (pam-entry
                                                                             (control
                                                                              "optional")
                                                                             (module
                                                                              oo7-module)
                                                                             (arguments '
                                                                              ("auto_start"))))))))
                                                           ((member (pam-service-name
                                                                     pam)
                                                                    '("passwd"))
                                                            (pam-service (inherit
                                                                          pam)
                                                                         (password
                                                                          (append
                                                                           (pam-service-password
                                                                            pam)
                                                                           (list
                                                                            (pam-entry
                                                                             (control
                                                                              "optional")
                                                                             (module
                                                                              oo7-module)))))))
                                                           (else pam))))))))))
