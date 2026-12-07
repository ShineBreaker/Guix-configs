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

;; 系统账户
;; 主机名、时区与 locale 之外是系统账户：root 与主力用户都用 fish。/etc 在 tmpfs 上每次开机重建，password 一律写 #f 即锁定标记，哈希不进仓库与 store；真正的哈希由 user-password 服务从 /var/lib/accounts/<user>.password-hash 经 chpasswd -e 原样注入，文件缺失或格式非法时账户保持锁定（fail-closed）。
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
   ;; @audio 组拿 rtprio 90 与无限 memlock 供实时音频；同时把用户单进程 nofile 提到
   ;; 1048576，避免 IDE 索引与大编译耗尽句柄。
   (service pam-limits-service-type
            (list (pam-limits-entry "@audio"
                                    'both
                                    'rtprio 90)
                  (pam-limits-entry "@audio"
                                    'both
                                    'memlock
                                    'unlimited)
                  (pam-limits-entry "*"
                                    'both
                                    'nofile 1048576)))
   ;; oo7 服务
   ;; oo7 的 pam_oo7.so 以 optional 挂进 greetd 与 login 的 auth/session 链（session 带 auto_start，daemon 未起时由 helper 持密码等 120 秒），并挂进 passwd 的 password 链，改密码时同步重加密钥匙串。自动登录不走 PAM auth，钥匙环由 niri 启动脚本用 secrets 保管的密码经 stdin 解锁 login 集合。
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
