;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/home/services.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu home services shepherd)
             (gnu packages admin)
             (gnu packages guile)
             (gnu packages package-management)
             (gnu packages version-control)
             (gnu services shepherd)
             (guix gexp)
             (jeans home services emacs-xyz)
             (jeans home services telemetry)
             (jeans packages emacs-xyz)
             (gnu packages))

(define %home-tool-services
  (append
   ;; WinApps 虚拟机冻结看门狗：探测 guest 死活，冻结时注入 NMI 触发转储，
   ;; 无效则 system_reset。
   (list (simple-service 'winapps-watchdog-service home-shepherd-service-type
                                    (list
                                     (shepherd-service
                                      (provision (list 'winapps-watchdog))
                                      (requirement '())
                                      (documentation "WinApps VM 冻结看门狗：探测 guest 死活，冻结时注入 NMI 触发转储，无效则 system_reset")
                                      (start #~(lambda args
                                                 ((make-forkexec-constructor
                                                   (list #$@(list (file-append guile-3.0
                                                                               "/bin/guile")
                                                                  "--no-auto-compile"
                                                                  (local-file
                                                                   "../../dotfiles/immutable/utilities/.local/bin/winapps-watchdog")))
                                                   #:environment-variables #$#~(environ)
                                                   #:log-file #$#~(string-append (or (getenv "XDG_STATE_HOME")
                                                                                   (string-append (getenv "HOME")
                                                                                                  "/.local/state"))
                                                                               "/shepherd/" #$(symbol->string 'winapps-watchdog)
                                                                               ".log"))
                                                  args)))
                                      (stop #~(make-kill-destructor))
                                      (auto-start? #t)
                                      (one-shot? #f)
                                      (respawn? #t)))))
        (let ([script
                     (program-file
                      "flatpak-profile-install"
                      #~(begin
                          (use-modules (ice-9 rdelim)
                                       (ice-9 popen)
                                       (srfi srfi-1)
                                       (srfi srfi-13))
                          (define flatpak #$(file-append flatpak "/bin/flatpak"))
                          (define apps-file #$(local-file "../../source/files/flatpak/apps.list"))
                          (define (read-lines path)
                            (call-with-input-file path
                              (lambda (port)
                                (let loop ([acc '()])
                                  (let ([line (read-line port)])
                                    (if (eof-object? line)
                                        (reverse acc)
                                        (loop (cons line acc))))))))
                          (define (run-lines command)
                            (let* ([port (open-input-pipe command)]
                                   [lines (let loop ([acc '()])
                                            (let ([line (read-line port)])
                                              (if (eof-object? line)
                                                  (reverse acc)
                                                  (loop (cons line acc)))))])
                              (close-pipe port)
                              lines))
                          (define wanted
                            (filter (lambda (line)
                                      (and (not (string-null? line))
                                           (not (char=? (string-ref line 0) #\#))))
                                    (map string-trim-both (read-lines apps-file))))
                          (define installed
                            (filter (lambda (line) (not (string-null? line)))
                                    (map string-trim-both
                                         (run-lines
                                          (string-append flatpak " list --app --columns=application")))))
                          (define missing (lset-difference string= wanted installed))
                          ;; 新机首跑时 flathub remote 尚未注册，install 必败；remote-add
                          ;; --if-not-exists 幂等，每次运行前确保 remote 存在。
                          (system* flatpak "remote-add" "--user" "--if-not-exists"
                                   "flathub" "https://dl.flathub.org/repo/flathub.flatpakrepo")
                          (if (null? missing)
                              (begin
                                (format #t "flatpak: 清单内 ~a 个应用已齐~%" (length wanted))
                                (exit 0))
                              (begin
                                (format #t "flatpak: 安装 ~a 个缺失应用：~{~a ~}~%"
                                        (length missing) missing)
                                (exit (if (zero? (apply system* flatpak
                                                        "install" "--user" "-y" "flathub"
                                                        missing))
                                          0
                                          1))))))])
                ;; source/files/flatpak/apps.list 登记用户级 flatpak 应用。本服务
                ;; 每次登录做差集，只装尚未存在的条目，幂等；离线或 flathub
                ;; remote 缺失时不阻塞会话，可 herd start flatpak-profile-install
                ;; 重试。应用更新归 auto-update 里的定时器，职责不重叠。
                (list (simple-service 'flatpak-profile-install
                                      home-shepherd-service-type
                                      (list (shepherd-service
                                             (provision (list 'flatpak-profile-install))
                                             (requirement '())
                                             (documentation "按 source/files/flatpak/apps.list 安装缺失的用户级 flatpak 应用（幂等）。")
                                             (start #~(lambda args
                                                        ((make-forkexec-constructor
                                                          (list #$@(list script))
                                                          #:environment-variables #$#~(environ)
                                                          #:log-file #$#~(string-append (or (getenv "XDG_STATE_HOME")
                                                                                          (string-append (getenv "HOME")
                                                                                                         "/.local/state"))
                                                                                      "/shepherd/" #$(symbol->string 'flatpak-profile-install)
                                                                                      ".log"))
                                                         args)))
                                             (stop #~(make-kill-destructor))
                                             (auto-start? #t)
                                             (one-shot? #t)
                                             (respawn? #f))))))
        ;; 只用于无法仅靠 Guix 安装与管理的服务：$ADHOC_SERVICES_DIR（默认
        ;; ~/.local/share/adhoc-services）下 <名称>.scm 即 shepherd 原生服务定义，
        ;; 有定义就交给 shepherd，没有就什么都不发生，不留永久故障态。会话启动后
        ;; 跑一次 reload；安装用 adhoc-services enable <名称> < <定义>。
        (list (simple-service 'adhoc-services home-shepherd-service-type
                                    (list (shepherd-service
                                           (provision (list 'adhoc-services))
                                           (requirement '(dbus))
                                           (documentation "扫描 ad-hoc 服务目录并交给 shepherd 管理（一次性触发）")
                                           (start #~(lambda args
                                                      ((make-forkexec-constructor
                                                        (list #$@(list (file-append guile-3.0 "/bin/guile")
                                                                       "--no-auto-compile"
                                                                       (local-file
                                                                        "../../dotfiles/mutable/tools/adhoc-services/.local/bin/adhoc-services")
                                                                       "reload"))
                                                        #:environment-variables #$#~(environ)
                                                        #:log-file #$#~(string-append (or (getenv "XDG_STATE_HOME")
                                                                                        (string-append (getenv "HOME")
                                                                                                       "/.local/state"))
                                                                                    "/shepherd/" #$(symbol->string 'adhoc-services)
                                                                                    ".log"))
                                                       args)))
                                           (stop #~(make-kill-destructor))
                                           (auto-start? #t)
                                           (one-shot? #t)
                                           (respawn? #t)))))
        ;; 持有 /dev/cpu_dma_latency 并写入 0，强制 CPU 保持浅层 C-state 以消除
        ;; 唤醒抖动。默认不自启，由 ac-cpu-dma-policy 每 5 秒轮询
        ;; /sys/class/power_supply 按外接电源启停（root 侧 udev 与 tuned 操不到
        ;; 用户 shepherd，只能轮询 sysfs）；也可 herd start/stop cpu-dma-latency。
        (list (simple-service 'cpu-dma-latency-service home-shepherd-service-type
                                    (list (shepherd-service
                                           (provision (list 'cpu-dma-latency))
                                           (requirement '())
                                           (documentation "Hold /dev/cpu_dma_latency=0 to keep C-states shallow.")
                                           (start #~(lambda args
                                                      ((make-forkexec-constructor
                                                        (list #$@(list
                                                                  (program-file
                                                                   "cpu-dma-latency"
                                                                   #~(begin
                                                                       (use-modules (ice-9 binary-ports))
                                                                       (let ([port (open-file "/dev/cpu_dma_latency" "wb")])
                                                                         (put-bytevector port #vu8(0 0 0 0))
                                                                         (force-output port)
                                                                         (let loop ()
                                                                           (sleep 86400)
                                                                           (loop)))))))
                                                        #:environment-variables #$#~(environ)
                                                        #:log-file #$#~(string-append (or (getenv "XDG_STATE_HOME")
                                                                                        (string-append (getenv "HOME")
                                                                                                       "/.local/state"))
                                                                                    "/shepherd/" #$(symbol->string 'cpu-dma-latency)
                                                                                    ".log"))
                                                       args)))
                                           (stop #~(make-kill-destructor))
                                           (auto-start? #f)
                                           (one-shot? #f)
                                           (respawn? #f))
                                          (shepherd-service
                                           (provision (list 'ac-cpu-dma-policy))
                                           (requirement '())
                                           (documentation "Start cpu-dma-latency while external power is connected.")
                                           (start #~(lambda args
                                                      ((make-forkexec-constructor
                                                        (list #$@(list
                                                                  (program-file
                                                                   "ac-cpu-dma-policy"
                                                                   #~(begin
                                                                       (use-modules (ice-9 ftw)
                                                                                    (ice-9 rdelim))
                                                                       (define herd #$(file-append shepherd "/bin/herd"))
                                                                  
                                                                       (define (read-line-if-readable path)
                                                                         (false-if-exception
                                                                          (call-with-input-file path read-line)))
                                                                  
                                                                       (define (mains-online?)
                                                                         (let loop ([devices (or (scandir "/sys/class/power_supply") '())])
                                                                           (if (null? devices)
                                                                               #f
                                                                               (let* ([device (car devices)]
                                                                                      [base (string-append "/sys/class/power_supply/" device)])
                                                                                 (if (and (not (member device '("." "..")))
                                                                                          (string=? (or (read-line-if-readable
                                                                                                         (string-append base "/type")) "")
                                                                                                    "Mains")
                                                                                          (string=? (or (read-line-if-readable
                                                                                                         (string-append base "/online")) "")
                                                                                                    "1"))
                                                                                     #t
                                                                                     (loop (cdr devices)))))))
                                                                  
                                                                       (let loop ([state #f])
                                                                         (let ([now (mains-online?)])
                                                                           (if (eq? now state)
                                                                               (begin
                                                                                 (sleep 5)
                                                                                 (loop state))
                                                                               (let ([action (if now "start" "stop")])
                                                                                 (if (zero? (system* herd action "cpu-dma-latency"))
                                                                                     (begin
                                                                                       (sleep 5)
                                                                                       (loop now))
                                                                                     (begin
                                                                                       (format (current-error-port)
                                                                                               "ac-cpu-dma-policy: herd ~a cpu-dma-latency 失败~%"
                                                                                               action)
                                                                                       (sleep 5)
                                                                                       (loop state)))))))))))
                                                        #:environment-variables #$#~(environ)
                                                        #:log-file #$#~(string-append (or (getenv "XDG_STATE_HOME")
                                                                                        (string-append (getenv "HOME")
                                                                                                       "/.local/state"))
                                                                                    "/shepherd/" #$(symbol->string 'ac-cpu-dma-policy)
                                                                                    ".log"))
                                                       args)))
                                           (stop #~(make-kill-destructor))
                                           (auto-start? #t)
                                           (one-shot? #f)
                                           (respawn? #t)))))
        ;; elogind 的电源键与合盖 lock 动作只发 login1 的 Session.Lock 信号，不
        ;; 拉起锁屏程序，nosdshell 自己也不订阅，硬件按键因此无人响应。本脚本用
        ;; gdbus monitor 订阅 Session.Lock() 与 Manager.PrepareForSleep(true)，
        ;; 唤醒的 false 不匹配；命中后调 nosdshell ipc call lockScreen lock。
        ;; 两个命令按名查找，退出后由 Shepherd respawn 重试。
        (list (simple-service 'logind-lock-bridge-service home-shepherd-service-type
                                    (list (shepherd-service
                                           (provision (list 'logind-lock-bridge))
                                           (requirement '(graphical-session))
                                           (documentation "Bridge logind Lock/PrepareForSleep signals to nosdshell lock.")
                                           (start #~(lambda args
                                                      ((make-forkexec-constructor
                                                        (list #$@(list (file-append guile-3.0 "/bin/guile")
                                                                       "--no-auto-compile"
                                                                       (local-file "../../tmp/logind-lock-bridge.scm")))
                                                        #:environment-variables #$#~(environ)
                                                        #:log-file #$#~(string-append (or (getenv "XDG_STATE_HOME")
                                                                                        (string-append (getenv "HOME")
                                                                                                       "/.local/state"))
                                                                                    "/shepherd/" #$(symbol->string 'logind-lock-bridge)
                                                                                    ".log"))
                                                       args)))
                                           (stop #~(make-kill-destructor))
                                           (auto-start? #t)
                                           (one-shot? #f)
                                           (respawn? #t)))))
        (let ([flatpak-update
                     (program-file
                      "flatpak-user-update"
                      #~(begin
                          (use-modules (ice-9 ftw)
                                       (ice-9 rdelim)
                                       (srfi srfi-1)
                                       (srfi srfi-13))
                          (define (online? name)
                            (let ([line (false-if-exception
                                         (call-with-input-file
                                             (string-append "/sys/class/power_supply/"
                                                            name "/online")
                                           read-line))])
                              (and line (string=? (string-trim-both line) "1"))))
                          (define (mains-online?)
                            (any (lambda (name)
                                   (and (string-prefix? "A" name)
                                        (online? name)))
                                 (or (scandir "/sys/class/power_supply") '())))
                          (if (not (mains-online?))
                              (exit 0)
                              (exit (if (zero? (system* #$(file-append flatpak "/bin/flatpak")
                                                        "update" "--user" "-y"))
                                        0
                                        1)))))])
                ;; 每周六 18:00 更新用户级 flatpak 应用，只在接通外接电源时执行
                ;; （flatpak update --user -y），拔电时直接成功退出，不阻塞下次
                ;; 触发。
                (list (simple-service 'auto-update home-shepherd-service-type
                                      (list
                                       (shepherd-timer '(flatpak-user-update)
                                                       #~(calendar-event #:days-of-week '(saturday)
                                                                         #:hours '(18)
                                                                         #:minutes '(0))
                                                       #~(#$flatpak-update)
                                                       #:requirement '(dbus))))))
        (let ([backup-script
                     (program-file
                      "kb-backup"
                      #~(begin
                          (use-modules (guix build utils)
                                       (ice-9 popen)
                                       (ice-9 rdelim)
                                       (srfi srfi-19))
                          (define home (or (getenv "HOME") "/"))
                          (define repo (string-append home "/Documents/Org"))
                          (define log-path (string-append home "/.cache/kb-backup.log"))
                          (define git #$(file-append git "/bin/git"))
                          ;; 配了远程就推送，本地 git 之外多一份异地副本；未配远程时跳过。
                          (define (has-remote?)
                            (let ([port (open-input-pipe (string-append git " remote"))])
                              (let ([line (read-line port)])
                                (close-pipe port)
                                (not (eof-object? line)))))
                          (define (timestamp)
                            (strftime "%Y-%m-%d %H:%M:%S"
                                      (localtime (time-second (current-time)))))
                          (define (run port . args)
                            (parameterize ((current-output-port port)
                                           (current-error-port port))
                              (apply system* git args)))
                          (mkdir-p (dirname log-path))
                          (let ([port (open-file log-path "a")])
                            (define (warn)
                              (format port "[~a] WARN: Org 知识库备份失败，详见上方 git 输出~%"
                                      (timestamp))
                              (force-output port))
                            (let ([success
                                   (catch #t
                                     (lambda ()
                                       (if (not (file-is-directory? repo))
                                           #f
                                           (let ([old (getcwd)])
                                             (dynamic-wind
                                               (lambda () (chdir repo))
                                               (lambda ()
                                                 (and (zero? (run port "add" "-A"))
                                                      ;; diff --cached --quiet 的退出码语义是
                                                      ;; 「是否有差异」：无改动退 0、有改动退 1。
                                                      ;; 无改动无需 commit 直接成功；有改动才提交。
                                                      ;; 不能用 or 短路——方向会倒挂。
                                                      (if (zero? (run port "diff" "--cached"
                                                                      "--quiet"))
                                                          #t
                                                          (zero? (run port "commit" "-m"
                                                                      (string-append
                                                                       "chore(backup): auto "
                                                                       (timestamp)))))
                                                      ;; 有远程时推送；离线或认证失败会进 WARN，
                                                      ;; 让“备份没推上去”可见而不是静默成功。
                                                      (or (not (has-remote?))
                                                          (zero? (run port "push" "--quiet"))))
                                               (lambda () (chdir old)))))))
                                     (lambda args #f))])
                              (unless success (warn)))
                            (close-port port))
                          (exit 0)))])
                ;; 每日 22:00 为 ~/Documents/Org 生成 Git 提交，配了远程时再推送
                ;; 一份异地副本。无改动时静默跳过，失败只写 ~/.cache/kb-backup.log
                ;; 告警，退出码恒为 0。
                (list (simple-service 'kb-backup home-shepherd-service-type
                                      (list (shepherd-timer '(kb-backup)
                                                            #~(calendar-event #:hours '(22)
                                                                              #:minutes '(0))
                                                            #~(#$backup-script))))))))

(define %home-neomacs-service
  (list (service home-neomacs-service-type
                             (home-neomacs-configuration
                              (shepherd-requirement '(graphical-session))
                              (neomacs neomacs-next)
                              (packages (specifications->manifest
                                         '("emacs-expreg"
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
                                           "emacs-colorful-mode")))))))

(define %home-telemetry-service
  (list (service home-telemetry-service-type)))
