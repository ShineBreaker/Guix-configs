;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/fs-services.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu services shepherd)
             (guix gexp)
             (guix modules)
             (gnu packages base))

;; /tmp 挂在持久化 Btrfs 子卷上（避免超大临时文件撑爆内存 tmpfs），每次开机主动
;; 清空历史残留。清理后在 /run/cleanup-tmp-done 写标记，运行期 reconfigure 不会
;; 误删正在使用的临时文件；cleanup-/tmp-prereq 把它注入 user-processes 依赖链，
;; 保证任何用户服务启动前 /tmp 已清空并设好 1777 粘滞位。
(define %system-fs-services
  (list (simple-service 'cleanup-/tmp shepherd-root-service-type
                        (list (shepherd-service
                               (provision (list 'cleanup-/tmp))
                               (requirement '(file-systems))
                               (documentation "Empty /tmp once per boot.")
                               (one-shot? #t)
                               (auto-start? #t)
                               (respawn? #t)
                               (modules %default-modules)
                               (start (with-imported-modules (source-module-closure
                                                              '((guix build utils)))
                                                             #~(lambda ()
                                                                 (use-modules (guix build utils))
                                                                 (unless (file-exists? "/run/cleanup-tmp-done")
                                                                   (false-if-exception
                                                                    (invoke #$(file-append findutils "/bin/find")
                                                                            "/tmp" "-mindepth" "1" "-delete"))
                                                                   (chmod "/tmp" #o1777)
                                                                   (call-with-output-file "/run/cleanup-tmp-done"
                                                                     (lambda (port)
                                                                       (display "done" port))))
                                                                 #t)))
                               (stop #~(const #f)))))
     
           (simple-service 'cleanup-/tmp-prereq user-processes-service-type
                           (list 'cleanup-/tmp))))

;; GLib 把 Btrfs 子卷与 bind 挂载判为系统内部挂载并禁用回收站，需要用户态选项
;; x-gvfs-trash，而 Guix 挂载走 mount(2) 不写 /run/mount/utab。本服务在挂载完成
;; 后解析 /proc/self/mountinfo，给 /data 与 $HOME 下的子卷或 bind 挂载点写入
;; OPTS=x-gvfs-trash（0644），系统子卷保持禁用；read-line 由 #:modules 注入。
(define %system-trash-utab-service
  (list (simple-service 'trash-utab shepherd-root-service-type
                        (list (shepherd-service
                               (provision (list 'trash-utab))
                               (requirement '(file-systems))
                               (documentation "Inject x-gvfs-trash into /run/mount/utab for user data mounts.")
                               (one-shot? #t)
                               (auto-start? #t)
                               (respawn? #t)
                               (modules (cons '(ice-9 rdelim) %default-modules))
                               (start (with-imported-modules (source-module-closure '((guix build utils)))
                                                             #~(lambda ()
                                                                 (let ([home-prefix (string-append "/home/" #$username)]
                                                                       [entries '()])
                                                                   (define (source-of fields)
                                                                     (let loop ([fs (cdr fields)] [idx 1])
                                                                       (cond [(null? fs) #f]
                                                                             [(string=? (car fs) "-")
                                                                              (and (>= (length fields) (+ idx 3))
                                                                                   (list-ref fields (+ idx 2)))]
                                                                             [else (loop (cdr fs) (1+ idx))])))
                                                                   (call-with-input-file "/proc/self/mountinfo"
                                                                     (lambda (port)
                                                                       (let loop ()
                                                                         (let ([line (read-line port)])
                                                                           (unless (eof-object? line)
                                                                             (let ([fields (string-tokenize line)])
                                                                               (when (>= (length fields) 10)
                                                                                 (let ([id (list-ref fields 0)]
                                                                                       [root (list-ref fields 3)]
                                                                                       [target (list-ref fields 4)]
                                                                                       [source (source-of fields)])
                                                                                   (when (and source
                                                                                              (not (string=? root "/"))
                                                                                              (or (string=? target "/data")
                                                                                                  (string-prefix? home-prefix target)))
                                                                                     (set! entries
                                                                                           (cons (string-append
                                                                                                  "ID=" id " SRC=" source
                                                                                                  " TARGET=" target
                                                                                                  " ROOT=" root
                                                                                                  " OPTS=x-gvfs-trash")
                                                                                                 entries))))))
                                                                             (loop))))))
                                                                   (mkdir-p "/run/mount")
                                                                   (call-with-output-file "/run/mount/utab"
                                                                     (lambda (port)
                                                                       (for-each (lambda (entry)
                                                                                   (display entry port)
                                                                                   (newline port))
                                                                                 (reverse entries))))
                                                                   (chmod "/run/mount/utab" #o644)
                                                                   #t))))
                               (stop #~(const #f)))))))

;; 补 udisks2 的 ntfs3 挂载参数白名单，NTFS 分区按当前用户 uid/gid 可写挂载；
;; 参数文件是 tmp/mount_options.conf。
(define %system-udisks-service
  (list (simple-service 'udisks-ntfs3 etc-service-type
                              (list `("udisks2/mount_options.conf"
                                      ,(local-file "../../tmp/mount_options.conf"))))))
