;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/services.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu packages admin)
             (gnu packages video)
             (gnu services shepherd)
             (guix gexp)
             (guix modules)
             (jeans services nix-ld)
             (rosenthal utils packages)
             (gnu packages base)
             (gnu packages commencement)
             (gnu packages cups)
             (gnu packages gl)
             (gnu packages glib)
             (gnu packages gnupg)
             (gnu packages gnustep)
             (gnu packages gstreamer)
             (gnu packages linux)
             (gnu packages multiprecision)
             (gnu packages nss)
             (gnu packages tls)
             (gnu packages webkit)
             (gnu services databases)
             (gnu services base)
             (gnu packages guile))

;; 虚拟终端
;; TTY1 留给内核日志，TTY2–6 跑 kmscon，TTY7 交给 greetd 起图形会话。
(define %system-console-services
  (map (lambda (tty)
         ;; Pango 字体引擎加 24 号字，保证中日韩字符可读
         (service kmscon-service-type
                  (kmscon-configuration (virtual-terminal tty)
                                        (font-engine "pango")
                                        (font-size 24))))
       '("tty2" "tty3" "tty4" "tty5" "tty6")))

;; 存储守护
;; 需要 root 的系统级存储维护守护。
(define %system-base-daemons
  (let ([bees-uuid (machine-required 'btrfs-uuid)])
    (list
          ;; 保持 root 密码登录锁定
          (simple-service 'lock-root-password shepherd-root-service-type
                          (list (shepherd-service (provision (list 'lock-root-password))
                                                  (requirement '(user-processes))
                                                  (documentation
                                                   "Ensure root password authentication remains locked.")
                                                  (one-shot? #t)
                                                  (auto-start? #t)
                                                  (respawn? #t)
                                                  (start #~(make-forkexec-constructor
                                                            (list #$(file-append
                                                                     guile-3.0
                                                                     "/bin/guile")
                                                             "--no-auto-compile"
                                                             #$(local-file
                                                                "../../files/scripts/lock-root-password")
                                                             #$(file-append
                                                                shadow
                                                                "/bin/passwd"))
                                                            #:environment-variables
                                                            (environ)
                                                            #:log-file
                                                            "/home/brokenshine/.local/state/shepherd/lock-root-password.log"))
                                                  (stop #~(const #f)))))

          ;; 从 /var/lib/accounts 的哈希注入密码，tmpfs 根下 /etc/shadow 每次开机重建
          (simple-service 'user-password shepherd-root-service-type
                          (list (shepherd-service (provision (list 'user-password))
                                                  (requirement '(user-processes))
                                                  (documentation
                                                   "Apply the persistent password hash for the primary user at boot.")
                                                  (one-shot? #t)
                                                  (auto-start? #t)
                                                  (respawn? #t)
                                                  (start #~(make-forkexec-constructor
                                                            (list #$(file-append
                                                                     guile-3.0
                                                                     "/bin/guile")
                                                             "--no-auto-compile"
                                                             #$(local-file
                                                                "../../files/scripts/user-password-apply")
                                                             #$username
                                                             #$(file-append
                                                                shadow
                                                                "/sbin/chpasswd"))
                                                            #:environment-variables
                                                            (environ)
                                                            #:log-file
                                                            "/home/brokenshine/.local/state/shepherd/user-password.log"))
                                                  (stop #~(const #f)))))

          ;; Btrfs 在线去重，启动包装补齐 /dev/disk/by-uuid 软链
          (simple-service 'beesd shepherd-root-service-type
                          (list (shepherd-service (provision (list 'beesd))
                                                  (requirement '(file-systems
                                                                 user-processes))
                                                  (documentation
                                                   "btrfs 去重守护，低频扫描并按负载节流。")
                                                  (one-shot? #f)
                                                  (auto-start? #t)
                                                  (respawn? #t)
                                                  (start #~(make-forkexec-constructor
                                                            (list #$(file-append
                                                                     guile-3.0
                                                                     "/bin/guile")
                                                             "--no-auto-compile"
                                                             #$(local-file
                                                                "../../files/scripts/beesd-run")
                                                             #$bees-uuid
                                                             #$%luks-mapper
                                                             #$(file-append
                                                                util-linux
                                                                "/sbin")
                                                             #$(file-append (spec->pkg
                                                                             "bees")
                                                                "/sbin/beesd"))
                                                            #:log-file
                                                            "/var/log/beesd.log"))
                                                  (stop #~(make-kill-destructor)))))

          ;; UUID 与启动包装共用 information.scm 的 %btrfs-uuid
          (simple-service 'beesd-conf etc-service-type
                          (list `(,(string-append "bees/" bees-uuid ".conf") ,
                                  (plain-file "bees.conf"
                                              (string-append "UUID=\""
                                               (machine-required 'btrfs-uuid)
                                               "\"\n"
                                               "DB_SIZE=$((128*1024*1024))\n"
                                               "OPTIONS=\"--loadavg-target 5.0 --thread-count 4\"\n")))))

          (simple-service 'root-services shepherd-root-service-type
                          (list (shepherd-timer '(fstrim)
                                                #~(calendar-event
                                                   #:days-of-week '(sunday)
                                                   #:hours '(19)
                                                   #:minutes '(0))
                                                #~(#$(file-append util-linux
                                                      "/sbin/fstrim") "-av")
                                                #:requirement '(file-systems))

                                (shepherd-timer '(guix-gc)
                                                #~(calendar-event
                                                   #:days-of-week '(sunday)
                                                   #:hours '(18)
                                                   #:minutes '(0))
                                                #~("/run/current-system/profile/bin/guix"
                                                   "gc" "-d" "14d" "-F" "20G")
                                                #:requirement '(user-processes
                                                                guix-daemon))))

          ;; 磁盘休眠时跳过自检
          (simple-service 'smartd shepherd-root-service-type
                          (list (shepherd-service (provision (list 'smartd))
                                                  (requirement '(file-systems))
                                                  (documentation
                                                   "S.M.A.R.T. 磁盘健康监控守护。")
                                                  (one-shot? #f)
                                                  (auto-start? #t)
                                                  (respawn? #t)
                                                  (start #~(make-forkexec-constructor
                                                            (list #$@(list (file-append
                                                                            (spec->pkg
                                                                             "smartmontools")
                                                                            "/sbin/smartd")
                                                                      "-n"))
                                                            #:log-file
                                                            "/var/log/smartd.log"))
                                                  (stop #~(make-kill-destructor)))))

          ;; 每日 02:00 短自检，每周六 03:00 长自检
          (simple-service 'smartd-conf etc-service-type
                          (list `("smartd.conf" ,(local-file
                                                  "../../files/rules/smartd.conf")))))))

;; MySQL 数据目录
;; 目录位置声明一次，服务与激活期属主同步脚本共用。
(define %system-mysql-datadir "/var/lib/mysql")

;; 核心服务
;; 系统核心服务清单。
(define %system-core-services
  (list
   ;; nix-ld 暴露动态链接器与共享库集合，让第三方预编译二进制在非 FHS 布局下运行
   (service nix-ld-service-type
            (nix-ld-configuration (libraries (append %default-nix-ld-libraries
                                              (list
                                               ;; 编译工具链
                                               gcc-toolchain

                                               ;; 多媒体与图形
                                               ffmpeg
                                               gstreamer
                                               gst-plugins-base
                                               mesa

                                               ;; 加密与安全
                                               gmp
                                               libgpg-error
                                               nspr
                                               (list nss "lib/nss")
                                               p11-kit

                                               ;; 文件系统与压缩
                                               e2fsprogs
                                               fuse
                                               fuse-2

                                               ;; 桌面与浏览器引擎
                                               cups
                                               glibc-locales
                                               libglvnd
                                               libobjc2
                                               webkitgtk
                                               webkitgtk-for-gtk3
                                               webkitgtk-with-libsoup2)))))
   ;; 激活期在 /var/lib/dbus/machine-id 首次生成标识并链到 /etc/machine-id，之后只复用，避免克隆配置共享身份
   (simple-service 'persistent-machine-id activation-service-type
                   (with-imported-modules (source-module-closure '((guix build
                                                                    utils)))
                                          #~(begin
                                              (use-modules (guix build utils))
                                              (let* ([persistent
                                                      "/var/lib/dbus/machine-id"]
                                                     [etc "/etc/machine-id"]
                                                     [uuidgen #$(file-append
                                                                 dbus
                                                                 "/bin/dbus-uuidgen")])
                                                (define (valid-id? file)
                                                  ;; 只依赖核心字符端口：恰好 32 个十六进制字符，允许末尾一个换行
                                                  (false-if-exception (call-with-input-file file
                                                                        (lambda 
                                                                                (port)
                                                                          (let loop
                                                                            ([index
                                                                              0])
                                                                            (let 
                                                                                 (
                                                                                  [char
                                                                                   (read-char
                                                                                    port)])
                                                                              (cond
                                                                                
                                                                                [
                                                                                 (=
                                                                                  index
                                                                                  32)
                                                                                 
                                                                                 (or
                                                                                  (eof-object?
                                                                                   char)
                                                                                  
                                                                                  (eqv?
                                                                                   char
                                                                                   #\newline))]
                                                                                
                                                                                [
                                                                                 (not
                                                                                  (char?
                                                                                   char))
                                                                                 #f]
                                                                                
                                                                                [
                                                                                 (or
                                                                                  (char-numeric?
                                                                                   char)
                                                                                  
                                                                                  (and
                                                                                   (char>=?
                                                                                    char
                                                                                    #\a)
                                                                                   
                                                                                   (char<=?
                                                                                    char
                                                                                    #\f)))
                                                                                 
                                                                                 (loop
                                                                                  (1+
                                                                                   index))]
                                                                                
                                                                                [else
                                                                                 #f])))))))
                                                (mkdir-p "/var/lib/dbus")
                                                (unless (and (file-exists?
                                                              persistent)
                                                             (valid-id?
                                                              persistent))
                                                  (false-if-exception (delete-file
                                                                       persistent))
                                                  (invoke uuidgen
                                                          (string-append
                                                           "--ensure="
                                                           persistent)))
                                                (false-if-exception (delete-file
                                                                     etc))
                                                (symlink persistent etc)))))
   ;; 激活期按 data-dirs 在 <data-root> 与 $HOME 两侧建目录并修正属主；开机路径会被后续 bind 挂载覆盖，补齐源目录靠 blue rebuild；gexp 里机器查询须写 '#$(machine-required '…)，外层单引号不可省
   (simple-service 'create-xdg-dirs activation-service-type
                   (with-imported-modules (source-module-closure '((guix build
                                                                    utils)))
                                          #~(begin
                                              (use-modules (guix build utils))
                                              (mkdir-p #$(machine-required 'data-root))
                                              (chmod #$(machine-required 'data-root)
                                                     #o755)
                                              (let* ([pw (getpwnam #$username)]
                                                     [uid (passwd:uid pw)]
                                                     [gid (passwd:gid pw)]
                                                     [home (string-append
                                                            "/home/"
                                                            #$username)])
                                                (for-each (lambda (dir)
                                                            (let ([data-path (string-append #$
                                                                              (string-append
                                                                               (machine-required 'data-root)
                                                                               "/")
                                                                              dir)]
                                                                  [home-path (string-append
                                                                              home
                                                                              "/"
                                                                              dir)])
                                                              (mkdir-p
                                                               data-path)
                                                              (chown data-path
                                                               uid gid)
                                                              (mkdir-p
                                                               home-path)
                                                              (chown home-path
                                                               uid gid)
                                                              (chmod home-path
                                                               #o755)))
                                                          '#$(machine-required 'data-dirs))))))
   (service mysql-service-type
            (mysql-configuration (datadir %system-mysql-datadir)))
   ;; 属主同步必须先于 mysqld，故放激活期：shepherd 的 forkexec 不等子进程，清单顺序保证不了 chown 在前
   (simple-service 'mysql-datadir-owner activation-service-type
                   #~(unless (zero? (system* #$(file-append guile-3.0
                                                            "/bin/guile")
                                             "--no-auto-compile"
                                             #$(local-file
                                                "../../files/scripts/mysql-datadir-owner")
                                             #$%system-mysql-datadir))
                       (format (current-error-port)
                               "mysql 数据目录属主同步失败: ~a~%"
                               #$%system-mysql-datadir)))))

