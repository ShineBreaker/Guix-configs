;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; modules/system/base-services.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (bluebox packages blue)

             (gnu)
             (gnu home)
             (gnu home services)
             (gnu home services desktop)
             (gnu home services dotfiles)
             (gnu home services fontutils)
             (gnu home services gnupg)
             (gnu home services niri)
             (gnu home services shells)
             (gnu home services shepherd)
             (gnu home services sound)
             (gnu home services syncthing)
             (gnu home services xdg)
             (gnu packages admin)
             (gnu packages bash)
             (gnu packages freedesktop)
             (gnu packages guile)
             (gnu packages image)
             (gnu packages package-management)
             (gnu packages version-control)
             ((gnu packages power) #:hide (tuned))
             (gnu packages rust-apps)
             ((gnu packages video) #:select (kvmfr-linux-module))
             (gnu services)
             (gnu services linux)
             ((gnu services desktop) #:select (kanata-service-type kanata-configuration))
             (gnu services networking)
             (gnu services shepherd)
             (gnu system accounts)
             (gnu system nss)
             (gnu system pam)

             (guix channels)
             (guix download)
             (guix gexp)
             (guix git-download)
             (guix modules)
             (guix packages)
             (guix utils)

             (ice-9 match)

             (jeans home services desktop)
             (jeans home services emacs-xyz)
             (jeans home services hardware)
             (jeans home services telemetry)
             (jeans home services tools)
             (jeans packages android)
             (jeans packages desktop)
             (jeans packages emacs-xyz)
             (jeans packages hardware)
             (jeans packages java)
             (jeans services android)
             (jeans services hardware)
             (jeans services nix-ld)
             (jeans services tools)

             (nosd home services desktop)

             (nongnu packages firmware)
             (nongnu packages linux)
             (nongnu system linux-initrd)

             (rosenthal bootloader limine)
             (rosenthal home services desktop)
             (rosenthal packages networking)
             (rosenthal packages wm)
             (rosenthal services base)
             (rosenthal services desktop)
             (rosenthal services games)
             (rosenthal services networking)
             (rosenthal services shellutils)
             (rosenthal utils file)
             (rosenthal utils packages)

             (srfi srfi-1))

(use-package-modules android
                     base
                     commencement
                     compression
                     cups
                     fcitx5
                     firmware
                     freedesktop
                     games
                     gl
                     glib
                     gnome
                     gnupg
                     gnustep
                     golang-crypto
                     gstreamer
                     hardware
                     java
                     kde-internet
                     linux
                     multiprecision
                     nss
                     package-management
                     polkit
                     rust-apps
                     shells
                     tls
                     video
                     webkit
                     window-management
                     xdisorg)

(use-service-modules authentication
                     containers
                     databases
                     dbus
                     desktop
                     dns
                     guix
                     linux
                     pam-mount
                     pm
                     shepherd
                     sound
                     ssh
                     sysctl
                     virtualization
                     xorg)

(use-modules ((nongnu packages game-client) #:select (steam)))

(define %system-console-services
  (map (lambda (tty)
            (service kmscon-service-type
                     (kmscon-configuration (virtual-terminal tty)
                                           (font-engine "pango")
                                           (font-size 24))))
          '("tty2" "tty3" "tty4" "tty5" "tty6")))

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
