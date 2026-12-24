;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT

(use-modules (gnu home services)
             (gnu home services desktop)
             (gnu home services shepherd)
             (gnu home services sound)
             (gnu home services syncthing)
             (gnu packages base)
             (gnu packages fcitx5)
             (gnu packages freedesktop)
             (gnu packages glib)
             (gnu packages guile)
             (gnu packages kde-internet)
             (gnu packages linux)
             (gnu packages xdisorg)
             (gnu services shepherd)
             (guix gexp)
             (jeans home services desktop)
             (jeans home services hardware)
             (jeans home services tools)
             (rosenthal home services desktop)
             (jeans packages desktop)
             (rosenthal services desktop)
             (rosenthal utils packages))

;; 桌面服务
;; Home 桌面会话服务集合：dbus、音频、输入法与同步等。
(define %home-desktop-services
  (list (service home-dbus-service-type)

        (service home-fcitx5-service-type
                 (home-fcitx5-configuration (themes (list
                                                     fcitx5-material-color-theme))
                                            (input-method-editors (list
                                                                   msime-bin))
                                            (utilities (list fcitx5-configtool))))

        (service home-msime-service-type
                 (home-msime-configuration (online? #t)
                                           (voice? #f)
                                           (clipboard? #t)))

        (service home-nosdshell-service-type
                 (home-nosdshell-configuration (auto-start? #f)))

        (service home-network-manager-applet-service-type)

        (service home-opentabletdriver-service-type)

        (service home-pipewire-service-type)

        (service home-sunshine-service-type
                 (home-sunshine-configuration (auto-start? #f)))

        (service home-syncthing-service-type)
        ;; 用 ~/.local/share 同名文件遮住 oo7 包在 home profile 的 D-Bus 自动激活入口，避免与 Shepherd 的 oo7-daemon 抢 org.freedesktop.secrets
        (simple-service 'oo7-dbus-activation-mask home-xdg-data-files-service-type
                        (list `("dbus-1/services/org.freedesktop.secrets.service"
                                ,(mixed-text-file
                                  "org.freedesktop.secrets.service"
                                  "[D-BUS Service]\nName=org.freedesktop.secrets\nExec="
                                  (file-append coreutils-minimal "/bin/false")
                                  "\n"))))
        (simple-service 'essential-desktop-services home-shepherd-service-type
                        (list
                         ;; 启动脚本从 secrets 取密码经 stdin 喂入并直接 exec oo7-daemon --replace [--login]，异常退出由 Shepherd respawn 重启
                         (shepherd-service (provision (list 'oo7-daemon))
                                               (requirement '(dbus graphical-session))
                                               (documentation
                                                "freedesktop Secret Service 服务端（org.freedesktop.secrets）")
                                               (start (session-start #~(make-forkexec-constructor
                                                           (list #$(file-append guile-3.0 "/bin/guile")
                                                                 "--no-auto-compile"
                                                                 #$(local-file "../../files/scripts/oo7-daemon-start")
                                                                 #$(file-append oo7 "/libexec/oo7-daemon"))
                                                           #:environment-variables
                                                           (environ)
                                                           #:log-file
                                                           "/home/brokenshine/.local/state/shepherd/oo7-daemon.log")))
                                               (stop #~(make-kill-destructor))
                                               (one-shot? #f)
                                               (respawn? #t))

                             ;; FlClash 图形客户端与系统级 FlClash Helper 配合提供 TUN 代理。
                             (shepherd-service (provision (list 'flclash-app))
                                               (requirement '(dbus graphical-session))
                                               (documentation "FlClash desktop client.")
                                               (start (session-start #~(make-forkexec-constructor
                                                           (list #$(file-append
                                                                    (spec->pkg "flclash-bin")
                                                                    "/bin/FlClash"))
                                                           #:environment-variables
                                                           (environ)
                                                           #:log-file
                                                           "/home/brokenshine/.local/state/shepherd/flclash-app.log")))
                                               (stop #~(make-kill-destructor))
                                               (one-shot? #f)
                                               (respawn? #t))

                             ;; Magpie tray 作为独立图形进程运行，随 graphical-session 一起停止。
                             (shepherd-service (provision (list 'magpie-tray))
                                               (requirement '(dbus graphical-session))
                                               (documentation "Magpie tray application.")
                                               (start (session-start #~(make-forkexec-constructor
                                                           (list #$(file-append
                                                                    (spec->pkg "magpie-bin")
                                                                    "/bin/magpie")
                                                                 "tray")
                                                           #:environment-variables
                                                           (environ)
                                                           #:log-file
                                                           "/home/brokenshine/.local/state/shepherd/magpie-tray.log")))
                                               (stop #~(make-kill-destructor))
                                               (one-shot? #f)
                                               (respawn? #t))

                             ;; KDE Connect 后台守护进程自动运行，指示器仍由 kdeconnect 服务手动启动。
                             (shepherd-service (provision (list 'kdeconnectd))
                                               (requirement '(dbus graphical-session))
                                               (documentation "KDE Connect session daemon.")
                                               (start (session-start #~(make-forkexec-constructor
                                                           (list #$(file-append
                                                                    kdeconnect
                                                                    "/bin/kdeconnectd"))
                                                           #:environment-variables
                                                           (environ)
                                                           #:log-file
                                                           "/home/brokenshine/.local/state/shepherd/kdeconnectd.log")))
                                               (stop #~(make-kill-destructor))
                                               (one-shot? #f)
                                               (respawn? #t))

                             ;; nosd-helpers portal run 是主题状态权威进程并持有 Settings portal 后端总线名，显示变量经 session-start 在交接后求值
                             (shepherd-service (provision (list 'nosd-portal))
                                               (requirement '(dbus graphical-session))
                                               (documentation
                                                "nosdshell Settings portal 后端（nosd-helpers portal run）。")
                                               (start (session-start #~(make-forkexec-constructor
                                                           (list #$(file-append nosd-helpers "/bin/nosd-helpers")
                                                                 "portal" "run")
                                                           #:environment-variables
                                                           (environ)
                                                           #:log-file
                                                           "/home/brokenshine/.local/state/shepherd/nosd-portal.log")))
                                               (stop #~(make-kill-destructor))
                                               (one-shot? #f)
                                               (respawn? #t))


                              ;; auto-start? #f：交接不自动拉起，需手动 herd start
                              (shepherd-service (provision (list 'kdeconnect))
                                                (requirement '(dbus graphical-session kdeconnectd))
                                                (start (session-start #~(make-forkexec-constructor
                                                            (list #$@(list (file-append
                                                                            kdeconnect
                                                                            "/bin/kdeconnect-indicator")))
                                                            #:environment-variables
                                                            (environ)
                                                            #:log-file
                                                            "/home/brokenshine/.local/state/shepherd/kdeconnect.log")))
                                                (stop #~(make-kill-destructor))
                                                (auto-start? #f)
                                                (one-shot? #f)
                                                (respawn? #f))

                              (shepherd-service (provision (list 'mpris-proxy))
                                                (requirement '(dbus graphical-session))
                                                (start (session-start #~(make-forkexec-constructor
                                                            (list #$@(list (file-append
                                                                            bluez
                                                                            "/bin/mpris-proxy")))
                                                            #:environment-variables
                                                            (environ)
                                                            #:log-file
                                                            "/home/brokenshine/.local/state/shepherd/mpris-proxy.log")))
                                                (stop #~(make-kill-destructor))
                                                (one-shot? #f)
                                                (respawn? #t))

                              (shepherd-service (provision (list 'poweralertd))
                                                (requirement '(dbus graphical-session))
                                                (start (session-start #~(make-forkexec-constructor
                                                            (list #$@(list (file-append
                                                                            poweralertd
                                                                            "/bin/poweralertd")
                                                                           "-s"))
                                                            #:environment-variables
                                                            (environ)
                                                            #:log-file
                                                            "/home/brokenshine/.local/state/shepherd/poweralertd.log")))
                                                (stop #~(make-kill-destructor))
                                                (one-shot? #f)
                                                (respawn? #t))

                              (shepherd-service (provision (list 'clipsync))
                                                (requirement '(graphical-session))
                                                (documentation
                                                 "X11 与 Wayland CLIPBOARD 双向同步")
                                                (start (session-start #~(make-forkexec-constructor
                                                            (list #$@(list (file-append
                                                                            guile-3.0
                                                                            "/bin/guile")
                                                                      "--no-auto-compile"
                                                                      (local-file
                                                                       "../../files/scripts/clipsync.scm")))
                                                            #:environment-variables
                                                            (environ)
                                                            #:log-file
                                                            "/home/brokenshine/.local/state/shepherd/clipsync.log")))
                                                (stop #~(make-kill-destructor))
                                                (one-shot? #f)
                                                (respawn? #t))))))
