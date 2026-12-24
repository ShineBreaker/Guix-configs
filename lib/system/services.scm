;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/services.scm — 系统核心服务（账户、持久化与 MySQL）。

(use-modules (gnu packages admin)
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
             (gnu services)
             (gnu system accounts)
             (gnu system shadow)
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

;; 基础守护
;; 启动期注入用户密码，并注册 fstrim、guix-gc 与 smartd 维护任务。
(define %system-base-daemons
  (list
          ;; 从 /var/lib/accounts 的哈希注入密码，tmpfs 根下 /etc/shadow 每次开机重建
          (simple-service 'user-password shepherd-root-service-type
                          (list (shepherd-service (provision (list 'user-password))
                                                  (requirement '(user-processes))
                                                  (documentation
                                                   "Apply the persistent password hash for the primary user at boot.")
                                                  (one-shot? #t)
                                                  (respawn? #f)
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
                                                            "/home/brokenshine/.local/state/shepherd/user-password.log")))))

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
                                                  "../../files/rules/smartd.conf"))))))

;; MySQL 数据目录
;; MySQL 服务配置的 datadir 引用值，目录固定为 /var/lib/mysql。
(define %system-mysql-datadir "/var/lib/mysql")

;; MySQL 服务类型
;; 继承上游 mysql-service-type，并固定 mysql 账号 UID 979 / GID 968 对应 /var/lib/mysql 属主。
(define %mysql-service-type
  (service-type
   (inherit mysql-service-type)
   (extensions
    (map (lambda (extension)
           (if (eq? (service-extension-target extension) account-service-type)
               (service-extension
                account-service-type
                (lambda (_config)
                  (list (user-group (name "mysql")
                                    (id 968)
                                    (system? #t))
                        (user-account (name "mysql")
                                      (uid 979)
                                      (group "mysql")
                                      (system? #t)
                                      (comment "MariaDB/MySQL server user")
                                      (home-directory "/var/empty")
                                      (shell (file-append shadow "/sbin/nologin"))))))
               extension))
         (service-type-extensions mysql-service-type)))))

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
   ;; 激活期按 data-dirs 在 <data-root> 与 $HOME 两侧建目录并修正属主；开机路径会被后续 bind 挂载覆盖，补齐源目录靠重建系统（./apply.scm reconfigure）；gexp 里机器查询须写 '#$(machine-required '…)，外层单引号不可省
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
   (service %mysql-service-type
            (mysql-configuration (datadir %system-mysql-datadir)))))

