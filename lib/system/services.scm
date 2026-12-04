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
             (gnu services base))

;; 虚拟终端分区：TTY1 留给内核启动日志，TTY2 至 TTY6 跑 kmscon（Pango 字体引擎、
;; 24 号字，中日韩字符可读），TTY7 交给 greetd 起图形会话。
(define %system-console-services
  (map (lambda (tty)
            (service kmscon-service-type
                     (kmscon-configuration (virtual-terminal tty)
                                           (font-engine "pango")
                                           (font-size 24))))
          '("tty2" "tty3" "tty4" "tty5" "tty6")))

;; 需要 root 的系统级存储维护守护：user-password 从 /var/lib/accounts 的哈希注入
;; 密码（tmpfs 根下 /etc/shadow 每次开机重建）；beesd 做 Btrfs 在线去重，启动
;; 包装补齐 /dev/disk/by-uuid 软链，UUID 与启动包装共用 information.scm 的
;; %btrfs-uuid；smartd 每日 02:00 短自检、每周六 03:00 长自检，磁盘休眠时跳过。
(define %system-base-daemons
  (let ([bees-uuid %btrfs-uuid]
           [user-password-script
            (program-file
             "user-password-apply"
             #~(begin
                 (use-modules (ice-9 popen)
                              (ice-9 rdelim)
                              (srfi srfi-13))
                 (define user #$username)
                 (define hash-file
                   (string-append "/var/lib/accounts/" #$username ".password-hash"))
                 (define chpasswd-bin #$(file-append shadow "/sbin/chpasswd"))
                 (define (log message)
                   (format (current-error-port) "user-password: ~a~%" message))
                 (define (read-hash)
                   (catch #t
                     (lambda ()
                       (let ([line (with-input-from-file hash-file read-line)])
                         (and (string? line) line)))
                     (lambda args #f)))
                 (define (valid-hash? hash)
                   (and (>= (string-length hash) 2)
                        (char=? (string-ref hash 0) #\$)
                        (not (string-index hash #\:))
                        (not (string-index hash #\space))
                        (not (string-index hash (integer->char 9)))))
                 (let ([hash (read-hash)])
                   (cond
                    [(not (file-exists? hash-file))
                     (log (format #f "哈希文件缺失, 账户保持锁定: ~a" hash-file))
                     (exit 1)]
                    [(not (and hash (valid-hash? hash)))
                     (log (format #f "哈希内容非法, 账户保持锁定: ~a" hash-file))
                     (exit 1)]
                    [else
                     (let ([port (open-pipe* OPEN_WRITE chpasswd-bin "-e")])
                       (format port "~a:~a~%" user hash)
                       (force-output port)
                       (let ([status (close-pipe port)])
                         (if (zero? status)
                             (log (format #f "已注入用户 ~a 的密码哈希" user))
                             (begin
                               (log "chpasswd 失败, 账户保持锁定")
                               (exit 1)))))]))))])
       (list (simple-service 'lock-root-password shepherd-root-service-type
                             (list (shepherd-service
                                    (provision (list 'lock-root-password))
                                    (requirement '(user-processes))
                                    (documentation "Ensure root password authentication remains locked.")
                                    (one-shot? #t)
                                    (auto-start? #t)
                                    (respawn? #t)
                                    (modules %default-modules)
                                    (start #~(lambda _
                                               ;; /etc 在 tmpfs 根上，shadow 每次开机由 activation 重建，
                                               ;; password #f 直接落为锁定标记；这里再冗余上锁一次。
                                               (unless (zero? (system* #$(file-append shadow "/bin/passwd")
                                                                       "--lock" "root"))
                                                 (format (current-error-port)
                                                         "lock-root-password: passwd --lock root failed~%"))
                                               #t))
                                    (stop #~(const #f)))))
     
             (simple-service 'user-password shepherd-root-service-type
                             (list (shepherd-service
                                    (provision (list 'user-password))
                                    (requirement '(user-processes))
                                    (documentation "Apply the persistent password hash for the primary user at boot.")
                                    (one-shot? #t)
                                    (auto-start? #t)
                                    (respawn? #t)
                                    (modules %default-modules)
                                    (start #~(lambda _
                                               (zero? (system* #$user-password-script))))
                                    (stop #~(const #f)))))
     
             (simple-service 'beesd shepherd-root-service-type
                             (list (shepherd-service
                                    (provision (list 'beesd))
                                    (requirement '(file-systems user-processes))
                                    (documentation "btrfs 去重守护，低频扫描并按负载节流。")
                                    (one-shot? #f)
                                    (auto-start? #t)
                                    (respawn? #t)
                                    (start #~(make-forkexec-constructor
                                              (list #$@(list (program-file
                                                              "beesd-run"
                                                              (with-imported-modules '((guix build utils))
                                                                                     #~(begin
                                                                                         (use-modules (guix build utils))
                                                                                         (let ([link (string-append
                                                                                                      "/dev/disk/by-uuid/" #$bees-uuid)])
                                                                                           (mkdir-p "/dev/disk/by-uuid")
                                                                                           (false-if-exception (delete-file link))
                                                                                           (symlink (string-append "/dev/mapper/"
                                                                                                                   #$%luks-mapper) link)
                                                                                           (setenv "PATH"
                                                                                                   #$(file-append util-linux "/sbin"))
                                                                                           (execl #$(file-append (spec->pkg "bees") "/sbin/beesd")
                                                                                                  "beesd" #$bees-uuid)))))))
                                              #:log-file "/var/log/beesd.log"))
                                    (stop #~(make-kill-destructor)))))
     
             (simple-service 'beesd-conf etc-service-type
                             (list `(,(string-append "bees/" bees-uuid ".conf")
                                     ,(plain-file "bees.conf"
                                                  (string-append
                                                   "UUID=\"" %btrfs-uuid "\"\n"
                                                   "DB_SIZE=$((128*1024*1024))\n"
                                                   "OPTIONS=\"--loadavg-target 5.0 --thread-count 4\"\n")))))
     
             (simple-service 'root-services shepherd-root-service-type
                             (list (shepherd-timer '(fstrim)
                                                   #~(calendar-event
                                                      #:days-of-week '(sunday)
                                                      #:hours '(19)
                                                      #:minutes '(0))
                                                   #~(#$(file-append util-linux
                                                                     "/sbin/fstrim")
                                                        "-av")
                                                   #:requirement '(file-systems))
     
                                   (shepherd-timer '(guix-gc)
                                                   #~(calendar-event
                                                      #:days-of-week '(sunday)
                                                      #:hours '(18)
                                                      #:minutes '(0))
                                                   #~("/run/current-system/profile/bin/guix"
                                                      "gc"
                                                      "-d" "14d"
                                                      "-F" "20G")
                                                   #:requirement '(user-processes
                                                                   guix-daemon))))
     
             (simple-service 'smartd shepherd-root-service-type
                             (list (shepherd-service
                                    (provision (list 'smartd))
                                    (requirement '(file-systems))
                                    (documentation "S.M.A.R.T. 磁盘健康监控守护。")
                                    (one-shot? #f)
                                    (auto-start? #t)
                                    (respawn? #t)
                                    (start #~(make-forkexec-constructor
                                              (list #$@(list (file-append (spec->pkg "smartmontools") "/sbin/smartd") "-n"))
                                              #:log-file "/var/log/smartd.log"))
                                    (stop #~(make-kill-destructor)))))
     
             (simple-service 'smartd-conf etc-service-type
                             (list `("smartd.conf"
                                     ,(local-file "../../tmp/smartd.conf")))))))

;; nix-ld 暴露系统级动态链接器与共享库集合，让第三方预编译二进制（闭源 CLI、
;; AppImage、Python 轮子）在 Guix 的非 FHS 布局下直接运行。
(define %system-nix-ld-service
  (list (service nix-ld-service-type
                    (nix-ld-configuration
                     (libraries
                      (append
                       %default-nix-ld-libraries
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
                        webkitgtk-with-libsoup2)))))))

;; 根在 tmpfs 上每次重启清空，/etc/machine-id 不能烘焙进不可变 store。激活阶段
;; 在 /var/lib/dbus/machine-id 首次生成 32 位十六进制标识并把 /etc/machine-id
;; 链过去，此后只复用已有标识，避免克隆配置让多台机器共享同一身份。
(define %system-machine-id-service
  (list (simple-service 'persistent-machine-id activation-service-type
                           (with-imported-modules
                            (source-module-closure '((guix build utils)))
                            #~(begin
                                (use-modules (guix build utils))
                                (let* ([persistent "/var/lib/dbus/machine-id"]
                                       [etc "/etc/machine-id"]
                                       [uuidgen #$(file-append dbus "/bin/dbus-uuidgen")])
                                  (define (valid-id? file)
                                    ;; 只依赖核心字符端口：恰好 32 个十六进制字符，
                                    ;; 允许末尾一个换行。
                                    (false-if-exception
                                     (call-with-input-file
                                         file
                                       (lambda (port)
                                         (let loop ([index 0])
                                           (let ([char (read-char port)])
                                             (cond
                                              [(= index 32)
                                               (or (eof-object? char)
                                                   (eqv? char #\newline))]
                                              [(not (char? char)) #f]
                                              [(or (char-numeric? char)
                                                   (and (char>=? char #\a)
                                                        (char<=? char #\f)))
                                               (loop (1+ index))]
                                              [else #f])))))))
                                  (mkdir-p "/var/lib/dbus")
                                  (unless (and (file-exists? persistent)
                                               (valid-id? persistent))
                                    (false-if-exception (delete-file persistent))
                                    (invoke uuidgen
                                            (string-append "--ensure=" persistent)))
                                  (false-if-exception (delete-file etc))
                                  (symlink persistent etc)))))))

;; 激活阶段把 /data 设为 0755，并按 %data-dirs 在 /data/<dir> 与 $HOME/<dir> 两侧
;; 建目录、修正属主。activation 早于 /data 与 bind 挂载，开机路径会被后续挂载
;; 覆盖，真正补齐源目录的是 blue rebuild；'#$%data-dirs 的外层单引号不可省，
;; 否则构建期展开的列表会被当成函数调用。
(define %system-xdg-dirs-service
  (list (simple-service 'create-xdg-dirs activation-service-type
                           (with-imported-modules
                            (source-module-closure '((guix build utils)))
                            #~(begin
                                (use-modules (guix build utils))
                                (mkdir-p "/data")
                                (chmod "/data" #o755)
                                (let* ([pw (getpwnam #$username)]
                                       [uid (passwd:uid pw)]
                                       [gid (passwd:gid pw)]
                                       [home (string-append "/home/" #$username)])
                                  (for-each
                                   (lambda (dir)
                                     (let ([data-path (string-append "/data/" dir)]
                                           [home-path (string-append home "/" dir)])
                                       (mkdir-p data-path)
                                       (chown data-path uid gid)
                                       (mkdir-p home-path)
                                       (chown home-path uid gid)
                                       (chmod home-path #o755)))
                                   '#$%data-dirs)))))))

(define %system-mysql-service
  (list (service mysql-service-type)))
