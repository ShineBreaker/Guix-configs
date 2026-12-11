;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/fs-services.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu services shepherd)
             (guix gexp)
             (guix modules)
             (gnu packages base)
             (gnu packages guile))

;; /tmp 清理
;; 持久化 /tmp 每次开机清空并设 1777，同时挂载户用回收站与 ntfs3 参数。
(define %system-fs-services
  (list
        ;; /tmp 挂在 Btrfs 子卷，start 同步清理并在 /run/cleanup-tmp-done 写标记防 reconfigure 重清；同时补建 /tmp/.X11-unix（与 x11-socket-directory 并行）
        (simple-service 'cleanup-/tmp shepherd-root-service-type
                        (list (shepherd-service (provision (list 'cleanup-/tmp))
                                                (requirement '(file-systems))
                                                (documentation
                                                 "Empty /tmp once per boot.")
                                                (one-shot? #t)
                                                (auto-start? #t)
                                                (respawn? #t)
                                                (start #~(lambda _
                                                          (zero? (system* #$(file-append
                                                                             guile-3.0
                                                                             "/bin/guile")
                                                                          "--no-auto-compile"
                                                                          #$(local-file
                                                                             "../../files/scripts/cleanup-tmp")
                                                                          #$(file-append
                                                                             findutils
                                                                             "/bin/find")))))
                                                (stop #~(const #f)))))

        (simple-service 'cleanup-/tmp-prereq user-processes-service-type
                        (list 'cleanup-/tmp))
        ;; GLib 把 Btrfs 子卷与 bind 挂载判为系统挂载并禁用回收站；本服务解析 mountinfo 为 /data 与 $HOME 写 x-gvfs-trash
        (simple-service 'trash-utab shepherd-root-service-type
                        (list (shepherd-service (provision (list 'trash-utab))
                                                (requirement '(file-systems))
                                                (documentation
                                                 "Inject x-gvfs-trash into /run/mount/utab for user data mounts.")
                                                (one-shot? #t)
                                                (auto-start? #t)
                                                (respawn? #t)
                                                (start #~(make-forkexec-constructor
                                                          (list #$(file-append
                                                                   guile-3.0
                                                                   "/bin/guile")
                                                           "--no-auto-compile"
                                                           #$(local-file
                                                              "../../files/scripts/trash-utab")
                                                           #$username)
                                                          #:environment-variables
                                                          (environ)
                                                          #:log-file
                                                          "/home/brokenshine/.local/state/shepherd/trash-utab.log"))
                                                (stop #~(const #f)))))
        ;; 补 udisks2 的 ntfs3 挂载参数白名单，NTFS 分区按当前用户 uid/gid 可写挂载；参数文件为 files/rules/mount_options.conf
        (simple-service 'udisks-ntfs3 etc-service-type
                        (list `("udisks2/mount_options.conf" ,(local-file
                                                               "../../files/rules/mount_options.conf"))))))

