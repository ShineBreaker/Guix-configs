;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/home/desktop.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu home services desktop)
             (gnu home services shepherd)
             (gnu home services sound)
             (gnu home services syncthing)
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
             (jeans packages desktop)
             (rosenthal services desktop))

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

        (service home-nosdshell-service-type)

        (service home-opentabletdriver-service-type)

        (service home-pipewire-service-type)

        (service home-sunshine-service-type)

        (service home-syncthing-service-type)
        (simple-service 'essential-desktop-services home-shepherd-service-type
                        (list
                         ;; 启动脚本 fork oo7-daemon --login 并从 secrets 取密码经 stdin 喂入，常驻监督并在其退出时随 Shepherd respawn 重启
                         (shepherd-service (provision (list 'oo7-daemon))
                                               (requirement '(graphical-session))
                                               (documentation
                                                "freedesktop Secret Service 服务端（org.freedesktop.secrets）")
                                               (start (session-start #~(make-forkexec-constructor
                                                           (list #$(file-append guile-3.0 "/bin/guile")
                                                                 "--no-auto-compile"
                                                                 #$(local-file "../../files/scripts/oo7-daemon-start")
                                                                 #$(file-append oo7 "/libexec/oo7-daemon")
                                                                 #$(file-append dbus "/bin/dbus-send"))
                                                           #:environment-variables
                                                           (environ)
                                                           #:log-file
                                                           "/home/brokenshine/.local/state/shepherd/oo7-daemon.log")))
                                               (stop #~(make-kill-destructor))
                                               (one-shot? #f)
                                               (respawn? #t))

                             ;; dex -a 扫描 ~/.config/autostart 与 profile/系统 XDG autostart 目录，登录时拉起 FlClash、magpie、fcitx5、kdeconnectd、nm-applet 等桌面应用
                             (shepherd-service (provision (list 'xdg-autostart))
                                               (requirement '(graphical-session))
                                               (documentation
                                                "执行 XDG autostart 条目（dex -a），拉起桌面应用。")
                                               (start (session-start #~(make-forkexec-constructor
                                                           (list #$(file-append dex "/bin/dex") "-a")
                                                           #:environment-variables
                                                           (environ)
                                                           #:log-file
                                                           "/home/brokenshine/.local/state/shepherd/xdg-autostart.log")))
                                               (stop #~(make-kill-destructor))
                                               (one-shot? #t)
                                               (respawn? #f))

                             ;; nosd-helpers portal run 是主题状态权威进程并持有 Settings portal 后端总线名，显示变量经 session-start 在交接后求值
                             (shepherd-service (provision (list 'nosd-portal))
                                               (requirement '(graphical-session))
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


                              ;; auto-start? #f：交接不自动拉起，需手动 herd start，与 lib/home/session.scm 的 %graphical-session-manual 同步
                              (shepherd-service (provision (list 'kdeconnect))
                                                (requirement '(graphical-session))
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
                                                (requirement '(graphical-session))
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
                                                (requirement '(graphical-session))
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
