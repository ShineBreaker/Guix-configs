;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/desktop.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu packages admin)
             (gnu packages guile)
             (gnu services desktop)
             (gnu services networking)
             (gnu system pam)
             (guix gexp)
             (jeans packages hardware)
             (jeans services tools)
             (rosenthal services base)
             (rosenthal utils packages)
             (rosenthal services games)
             (gnu services dbus)
             (gnu services xorg)
             (gnu services base))

;; 桌面服务裁剪
;; 在 %desktop-services 上删 GDM 与 mingetty，调整 elogind、guix 与 ntp
(define %system-desktop-modifications
  (modify-services %desktop-services
    (delete console-font-service-type)
    ;; 单击电源键与外接电源合盖设为 lock，长按沿用默认 ignore
    (elogind-service-type config =>
                          (elogind-configuration (inherit config)
                                                 (hibernate-mode '(shutdown))
                                                 (handle-lid-switch-external-power 'lock)
                                                 (handle-lid-switch-docked 'ignore)
                                                 (handle-power-key 'lock)
                                                 (handle-suspend-key 'ignore)
                                                 (handle-hibernate-key 'ignore)))
    (delete gdm-service-type)
    ;; guix 守护进程绑本地代理 127.0.0.1:7890，gc-keep-outputs 设 no，gc-keep-derivations 沿用默认 yes
    (guix-service-type config =>
                       (%system-guix-configuration config))
    (delete mingetty-service-type)
    (ntp-service-type config =>
                      (ntp-configuration (inherit config)
                                         (servers (list (ntp-server (type 'pool)
                                                                    (address
                                                                     "cn.pool.ntp.org")
                                                                    (options '
                                                                             ("iburst")))
                                                        (ntp-server (type 'server)
                                                                    (address
                                                                     "ntp.aliyun.com")
                                                                    (options '
                                                                             ("iburst")))
                                                        (ntp-server (type 'server)
                                                                    (address
                                                                     "ntp.ntsc.ac.cn")
                                                                    (options '
                                                                             ("iburst")))))))
    (delete screen-locker-service-type)))

;; 图形会话登录器
;; greetd 的会话命令：经 Guile 运行 files/scripts/niri-session-launch，依赖以 store 路径经 argv 传入。
(define %system-niri-session-launcher
  (program-file "niri-session-launch"
                #~(apply execl #$(file-append guile-3.0 "/bin/guile")
                         #$(file-append guile-3.0 "/bin/guile")
                         "--no-auto-compile"
                         #$(local-file "../../files/scripts/niri-session-launch")
                         (list #$(file-append shepherd-for-home "/bin/herd")
                               #$(file-append (spec->pkg "niri") "/bin/niri")
                               #$(file-append (spec->pkg "dbus")
                                              "/bin/dbus-run-session")))))

;; 桌面附加服务
;; 指纹 PAM、greetd 登录、休眠 polkit 规则与游戏串流等
(define %system-desktop-services
  (list (simple-service 'block-qq-update hosts-service-type
                        (list (host "127.0.0.1" "qqpatch.gtimg.cn")))
        (simple-service 'fingerprint-pam pam-root-service-type
                        (list (pam-extension (transformer (lambda (pam)
                                                            (let ([fprint-entry
                                                                   (pam-entry (control
                                                                               "sufficient")
                                                                              
                                                                              (module
                                                                               (file-append
                                                                                fprintd-next
                                                                                "/lib/security/pam_fprintd.so")))])
                                                              (if (member (pam-service-name
                                                                           pam)
                                                                          '("greetd"
                                                                            "login"
                                                                            "polkit-1"))
                                                                  (pam-service
                                                                   (inherit
                                                                    pam)
                                                                   (auth (cons
                                                                          fprint-entry
                                                                          (pam-service-auth
                                                                           pam))))
                                                                  pam)))))))
        (service gamemode-service-type)
        (service gvfs-service-type)
        ;; greetd 在 TTY7 经登录器拉起 niri 会话（files/scripts/niri-session-launch），登出回落 tuigreet
        (service greetd-service-type
                 (greetd-configuration (greeter-supplementary-groups '("video"
                                                                       "audio"))
                                       (terminals (list (greetd-terminal-configuration
                                                         (terminal-vt "7")
                                                         (terminal-switch #t)
                                                         (default-session-command
                                                          (greetd-tuigreet-session))
                                                         (initial-session-user
                                                          username)
                                                         (initial-session-command
                                                          %system-niri-session-launcher))))))
        ;; 本地活跃会话用户免密执行 suspend、hibernate 与 hybrid-sleep，规则见 files/rules/50-hibernate.rules
        (simple-service 'hibernate-polkit polkit-service-type
                        (list (file-union "polkit-hibernate-rules"
                                          `(("share/polkit-1/rules.d/50-hibernate.rules" ,
                                             (local-file
                                              "../../files/rules/50-hibernate.rules"))))))
        (service sunshine-service-type)))

