;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/home/services.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu home services shepherd)
             (gnu packages admin)
             (gnu packages containers)
             (gnu packages emacs)
             (gnu packages guile)
             (gnu packages package-management)
             (gnu packages version-control)
             (gnu services shepherd)
             (guix gexp)
             (jeans home services telemetry)
             (jeans packages agent)
             (jeans packages emacs-xyz)
             (gnu packages)
             (rosenthal home services emacs))

;; 工具服务
;; WinApps 看门狗、flatpak、定时备份与 Emacs daemon 等 Home 工具类 Shepherd 服务。
(define %home-tool-services
  (list
   ;; WinApps 虚拟机冻结看门狗：探测 guest 死活，冻结时注入 NMI 触发转储，无效则 system_reset。
   (simple-service 'winapps-watchdog-service home-shepherd-service-type
                   (list (shepherd-service (provision (list 'winapps-watchdog))
                                           (requirement '())
                                           (documentation
                                            "WinApps VM 冻结看门狗：探测 guest 死活，冻结时注入 NMI 触发转储，无效则 system_reset")
                                           (start #~(make-forkexec-constructor
                                                     (list #$@(list (file-append
                                                                     guile-3.0
                                                                     "/bin/guile")
                                                               "--no-auto-compile"
                                                               (local-file
                                                                "../../dotfiles/immutable/utilities/.local/bin/winapps-watchdog")))
                                                     #:log-file
                                                     "/home/brokenshine/.local/state/shepherd/winapps-watchdog.log"))
                                           (stop #~(make-kill-destructor))
                                           (one-shot? #f)
                                           (respawn? #t))))
   ;; files/flatpak/apps.list 登记用户级 flatpak 应用。shepherd 启动与配置重载（herd load root）时做差集，只装尚未存在的条目，幂等；离线或 flathub remote 缺失时不阻塞会话，可 herd start flatpak-profile-install 重试。应用更新归 auto-update 里的定时器，职责不重叠。
   (simple-service 'flatpak-profile-install home-shepherd-service-type
                   (list (shepherd-service (provision (list 'flatpak-profile-install))
                                           (requirement '())
                                           (documentation
                                            "按 files/flatpak/apps.list 安装缺失的用户级 flatpak 应用（幂等）。")
                                           (start #~(make-forkexec-constructor
                                                     (list #$@(list (file-append
                                                                     guile-3.0
                                                                     "/bin/guile")
                                                               "--no-auto-compile"
                                                               (local-file
                                                                "../../files/scripts/flatpak-profile-install")
                                                               (file-append
                                                                flatpak
                                                                "/bin/flatpak")
                                                               (local-file
                                                                "../../files/flatpak/apps.list")))
                                                     #:log-file
                                                     "/home/brokenshine/.local/state/shepherd/flatpak-profile-install.log"))
                                           (stop #~(make-kill-destructor))
                                           (one-shot? #t)
                                           (respawn? #f))))
   ;; 只用于无法仅靠 Guix 安装与管理的服务：$ADHOC_SERVICES_DIR（默认~/.local/share/adhoc-services）下 <名称>.scm 即 shepherd 原生服务定义，有定义就交给 shepherd，没有就什么都不发生，不留永久故障态。shepherd 启动与配置重载（herd load root）时跑一次 reload；安装用 adhoc-services enable <名称> < <定义>。
   (simple-service 'adhoc-services home-shepherd-service-type
                   (list (shepherd-service (provision (list 'adhoc-services))
                                           (requirement '(dbus))
                                           (documentation
                                            "扫描 ad-hoc 服务目录并交给 shepherd 管理（一次性触发）")
                                           (start #~(make-forkexec-constructor
                                                     (list #$@(list (file-append
                                                                     guile-3.0
                                                                     "/bin/guile")
                                                               "--no-auto-compile"
                                                               (local-file
                                                                "../../dotfiles/mutable/tools/adhoc-services/.local/bin/adhoc-services")
                                                               "reload"))
                                                     #:log-file
                                                     "/home/brokenshine/.local/state/shepherd/adhoc-services.log"))
                                           (stop #~(make-kill-destructor))
                                           (one-shot? #t)
                                           (respawn? #t))))
   ;; 持有 /dev/cpu_dma_latency 并写入 0，强制 CPU 保持浅层 C-state 以消除唤醒抖动。默认不自启，由 ac-cpu-dma-policy 每 5 秒轮询/sys/class/power_supply 按外接电源启停（root 侧 udev 与 tuned 操不到用户 shepherd，只能轮询 sysfs）；也可 herd start/stop cpu-dma-latency。
   (simple-service 'cpu-dma-latency-service home-shepherd-service-type
                   (list (shepherd-service (provision (list 'cpu-dma-latency))
                                           (requirement '())
                                           (documentation
                                            "Hold /dev/cpu_dma_latency=0 to keep C-states shallow.")
                                           (start #~(make-forkexec-constructor
                                                     (list #$@(list (file-append
                                                                     guile-3.0
                                                                     "/bin/guile")
                                                               "--no-auto-compile"
                                                               (local-file
                                                                "../../files/scripts/cpu-dma-latency")))
                                                     #:log-file
                                                     "/home/brokenshine/.local/state/shepherd/cpu-dma-latency.log"))
                                           (stop #~(make-kill-destructor))
                                           (auto-start? #f)
                                           (one-shot? #f)
                                           (respawn? #f))
                         (shepherd-service (provision (list 'ac-cpu-dma-policy))
                                           (requirement '())
                                           (documentation
                                            "Start cpu-dma-latency while external power is connected.")
                                           (start #~(make-forkexec-constructor
                                                     (list #$@(list (file-append
                                                                     guile-3.0
                                                                     "/bin/guile")
                                                               "--no-auto-compile"
                                                               (local-file
                                                                "../../files/scripts/ac-cpu-dma-policy")
                                                               (file-append
                                                                shepherd
                                                                "/bin/herd")))
                                                     #:log-file
                                                     "/home/brokenshine/.local/state/shepherd/ac-cpu-dma-policy.log"))
                                           (stop #~(make-kill-destructor))
                                           (one-shot? #f)
                                           (respawn? #t))))
   ;; elogind 的电源键与合盖 lock 动作只发 login1 的 Session.Lock 信号，不拉起锁屏程序，nosdshell 自己也不订阅，硬件按键因此无人响应。本脚本用gdbus monitor 订阅 Session.Lock() 与 Manager.PrepareForSleep(true)，唤醒的 false 不匹配；命中后调 nosdshell ipc call lockScreen lock。两个命令按名查找，退出后由 Shepherd respawn 重试。
   (simple-service 'logind-lock-bridge-service home-shepherd-service-type
                   (list (shepherd-service (provision (list 'logind-lock-bridge))
                                           (requirement '(dbus graphical-session))
                                           (documentation
                                            "Bridge logind Lock/PrepareForSleep signals to nosdshell lock.")
                                           (start (session-start #~(make-forkexec-constructor
                                                       (list #$@(list (file-append
                                                                       guile-3.0
                                                                       "/bin/guile")
                                                                 "--no-auto-compile"
                                                                 (local-file
                                                                  "../../files/scripts/logind-lock-bridge.scm")))
                                                       #:environment-variables (environ)
                                                       #:log-file
                                                       "/home/brokenshine/.local/state/shepherd/logind-lock-bridge.log")))
                                           (stop #~(make-kill-destructor))
                                           (one-shot? #f)
                                           (respawn? #t))))
   ;; 每周六 18:00 更新用户级 flatpak 应用，只在接通外接电源时执行（flatpak update --user -y），拔电时直接成功退出，不阻塞下次触发。
   (simple-service 'auto-update home-shepherd-service-type
                   (list (shepherd-timer '(flatpak-user-update)
                                         #~(calendar-event #:days-of-week '(saturday)
                                                           #:hours '(18)
                                                           #:minutes '(0))
                                         #~(#$(file-append guile-3.0
                                                           "/bin/guile")
                                            "--no-auto-compile"
                                            #$(local-file
                                               "../../files/scripts/flatpak-user-update")
                                            #$(file-append flatpak
                                                           "/bin/flatpak"))
                                         #:requirement '(dbus))))
   ;; 每日 22:00 为 ~/Documents/Org 生成 Git 提交，配了远程时再推送一份异地副本。无改动时静默跳过，失败只写 ~/.cache/kb-backup.log告警，退出码恒为 0。
   (simple-service 'kb-backup home-shepherd-service-type
                   (list (shepherd-timer '(kb-backup)
                                         #~(calendar-event #:hours '(22)
                                                           #:minutes '(0))
                                         #~(#$(file-append guile-3.0
                                                           "/bin/guile")
                                            "--no-auto-compile"
                                            #$(local-file
                                               "../../files/scripts/kb-backup")
                                            #$(file-append git "/bin/git")))))
   ;; Emacs daemon：--fg-daemon 常驻，插件与辅助 CLI 收进 home-emacs profile；排到 graphical-session 之后启动，daemon 才能继承 WAYLAND_DISPLAY 开 GUI frame。
   (service home-emacs-service-type
            (home-emacs-configuration (emacs emacs-next-pgtk)
                                      (shepherd-requirement '(dbus graphical-session))
                                      (packages (specifications->manifest '("emacs-expreg"
                                                                            "emacs-dashboard"
                                                                            "emacs-nerd-icons"
                                                                            "emacs-minibuffer-line"
                                                                            "emacs-indent-bars"
                                                                            "emacs-goto-chg"
                                                                            "emacs-nov"
                                                                            "emacs-multiple-cursors"
                                                                            "emacs-expand-region"
                                                                            "emacs-vundo"
                                                                            "emacs-idle-highlight"
                                                                            "emacs-tempel"
                                                                            "emacs-geiser"
                                                                            "emacs-arei"
                                                                            "emacs-magit"
                                                                            "emacs-magit-fast"
                                                                            "emacs-diff-hl"
                                                                            "emacs-forge"
                                                                            "emacs-org-appear"
                                                                            "emacs-org-modern"
                                                                            "emacs-org-modern-indent"
                                                                            "emacs-olivetti"
                                                                            "emacs-org-roam"
                                                                            "emacs-emacsql"
                                                                            "emacs-markdown-mode"
                                                                            "emacs-apheleia"
                                                                            "emacs-dape"
                                                                            "emacs-envrc"
                                                                            "emacs-rainbow-delimiters"
                                                                            "emacs-fish-mode"
                                                                            "emacs-gdscript-mode"
                                                                            "emacs-kdl-mode"
                                                                            "emacs-nix-mode"
                                                                            "emacs-pdf-tools"
                                                                            "emacs-zig-mode"
                                                                            "emacs-jupyter"
                                                                            "emacs-agent-shell"
                                                                            "emacs-dsh"
                                                                            "emacs-guix"
                                                                            "emacs-ghostel"
                                                                            "emacs-agenote"
                                                                            "emacs-superchat"

                                                                            ;; Tree-sitter
                                                                            "tree-sitter"
                                                                            "tree-sitter-c"
                                                                            "tree-sitter-cpp"
                                                                            "tree-sitter-go"
                                                                            "tree-sitter-html"
                                                                            "tree-sitter-java"
                                                                            "tree-sitter-json"
                                                                            "tree-sitter-python"
                                                                            "tree-sitter-rust"
                                                                            "tree-sitter-typescript"
                                                                            "tree-sitter-javascript"

                                                                            ;; 命令行工具
                                                                            "aspell"
                                                                            "aspell-dict-en"
                                                                            "direnv"
                                                                            "git"
                                                                            "ripgrep"
                                                                            "sqlite"

                                                                            ;; IDE 补全与导航
                                                                            "emacs-vertico"
                                                                            "emacs-orderless"
                                                                            "emacs-marginalia"
                                                                            "emacs-consult"
                                                                            "emacs-embark"
                                                                            "emacs-corfu"
                                                                            "emacs-cape"
                                                                            "emacs-kind-icon"
                                                                            "emacs-eldoc-box"
                                                                            "emacs-treemacs"
                                                                            "emacs-treemacs-nerd-icons"
                                                                            "emacs-colorful-mode")))))
   ;; DeepSeek Harness Web 服务：随图形会话启动 dsh web（127.0.0.1:3080，信任尾网主机名），异常退出由 Shepherd 重启。
   (simple-service 'dsh-web-service home-shepherd-service-type
                   (list (shepherd-service (provision (list 'dsh-web))
                                           (requirement '(dbus graphical-session))
                                           (documentation
                                            "DeepSeek Harness Web server on 127.0.0.1:3080.")
                                           (start (session-start #~(make-forkexec-constructor
                                                       (list #$(file-append deepseek-harness-bin "/bin/dsh")
                                                             "web" "--no-open" "--port" "3080"
                                                             "--trusted-host" "brokenshine-laptop.tail3889e8.ts.net")
                                                       #:environment-variables
                                                       (append (environ)
                                                               (list "DSH_TELEMETRY_DISABLED=1"))
                                                       #:log-file
                                                       "/home/brokenshine/.local/state/dsh/web.log")))
                                           (stop #~(make-kill-destructor))
                                           (one-shot? #f)
                                           (respawn? #t))))
   ;; layerfs 的 docker 机器经 docker 别名与 podman 兼容套接字访问 Engine。
   (simple-service 'podman-api-socket home-shepherd-service-type
                   (list (shepherd-service (provision (list 'podman-api-socket))
                                           (requirement '())
                                           (documentation
                                            "Podman Docker-compatible API socket at $XDG_RUNTIME_DIR/podman/podman.sock.")
                                           (start #~(make-forkexec-constructor
                                                     (list #$(file-append podman "/bin/podman")
                                                           "system" "service" "--time" "0")
                                                     #:log-file
                                                     "/home/brokenshine/.local/state/shepherd/podman-api-socket.log"))
                                           (stop #~(make-kill-destructor))
                                           (one-shot? #f)
                                           (respawn? #t))))
   (service home-telemetry-service-type)))

