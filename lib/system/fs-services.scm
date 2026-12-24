;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/fs-services.scm — 文件系统一次性服务与 udisks2 挂载配置。

(use-modules (gnu services shepherd)
             (guix gexp)
             (guix modules)
             (gnu packages base)
             (gnu packages guile))

;; 文件系统服务
;; 持久化 /tmp 每次开机清空并设 1777，向 mount utab 注入回收站标记并配置 udisks2 NTFS 挂载参数。
(define %system-fs-services
  (list
        ;; /tmp 挂在 Btrfs 子卷，start 同步清理并在 /run/cleanup-tmp-done 写标记防 reconfigure 重清；同时补建 /tmp/.X11-unix（与 x11-socket-directory 并行）
        (simple-service 'cleanup-/tmp shepherd-root-service-type
                        (list (shepherd-service (provision (list 'cleanup-/tmp))
                                                (requirement '(file-systems))
                                                (documentation
                                                 "Empty /tmp once per boot.")
                                                (one-shot? #t)
                                                (respawn? #f)
                                                (start #~(lambda _
                                                          (zero? (system* #$(file-append
                                                                             guile-3.0
                                                                             "/bin/guile")
                                                                          "--no-auto-compile"
                                                                          #$(local-file
                                                                             "../../files/scripts/cleanup-tmp")
                                                                          #$(file-append
                                                                             findutils
                                                                             "/bin/find"))))))))

        (simple-service 'cleanup-/tmp-prereq user-processes-service-type
                        (list 'cleanup-/tmp))
        ;; GLib 把 Btrfs 子卷与 bind 挂载判为系统挂载并禁用回收站；本服务解析 mountinfo 为 /data 与 $HOME 写 x-gvfs-trash
        (simple-service 'trash-utab shepherd-root-service-type
                        (list (shepherd-service (provision (list 'trash-utab))
                                                (requirement '(file-systems))
                                                (documentation
                                                 "Inject x-gvfs-trash into /run/mount/utab for user data mounts.")
                                                (one-shot? #t)
                                                (respawn? #f)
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
                                                          "/home/brokenshine/.local/state/shepherd/trash-utab.log")))))
        ;; 补 udisks2 的 ntfs3 挂载参数白名单，NTFS 分区按当前用户 uid/gid 可写挂载；参数文件为 files/rules/mount_options.conf
        (simple-service 'udisks-ntfs3 etc-service-type
                        (list `("udisks2/mount_options.conf" ,(local-file
                                                               "../../files/rules/mount_options.conf"))))))

