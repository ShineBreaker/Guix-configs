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
;; /tmp 挂在持久化 Btrfs 子卷上（避免超大临时文件撑爆内存 tmpfs），每次开机主动清空历史残留。清理后在 /run/cleanup-tmp-done 写标记，运行期 reconfigure 不会误删正在使用的临时文件；cleanup-/tmp-prereq 把它注入 user-processes 依赖链，保证任何用户服务启动前 /tmp 已清空并设好 1777 粘滞位。
(define %system-fs-services
  (list (simple-service 'cleanup-/tmp shepherd-root-service-type
                        (list (shepherd-service (provision (list 'cleanup-/tmp))
                                                (requirement '(file-systems))
                                                (documentation
                                                 "Empty /tmp once per boot.")
                                                (one-shot? #t)
                                                (auto-start? #t)
                                                (respawn? #t)
                                                (start #~(make-forkexec-constructor
                                                          (list #$(file-append
                                                                   guile-3.0
                                                                   "/bin/guile")
                                                           "--no-auto-compile"
                                                           #$(local-file
                                                              "../../files/scripts/cleanup-tmp")
                                                           #$(file-append
                                                              findutils
                                                              "/bin/find"))
                                                          #:environment-variables
                                                          (environ)
                                                          #:log-file
                                                          "/home/brokenshine/.local/state/shepherd/cleanup-tmp.log"))
                                                (stop #~(const #f)))))

        (simple-service 'cleanup-/tmp-prereq user-processes-service-type
                        (list 'cleanup-/tmp))
        ;; 回收站挂载
        ;; GLib 把 Btrfs 子卷与 bind 挂载判为系统内部挂载并禁用回收站，需要用户态选项 x-gvfs-trash，而 Guix 挂载走 mount(2) 不写 /run/mount/utab。本服务在挂载完成后解析 /proc/self/mountinfo，给 /data 与 $HOME 下的子卷或 bind 挂载点写入 OPTS=x-gvfs-trash（0644），系统子卷保持禁用；read-line 由外部脚本自带模块。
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
        ;; 补 udisks2 的 ntfs3 挂载参数白名单，NTFS 分区按当前用户 uid/gid 可写挂载；
        ;; 参数文件是 files/rules/mount_options.conf。
        (simple-service 'udisks-ntfs3 etc-service-type
                        (list `("udisks2/mount_options.conf" ,(local-file
                                                               "../../files/rules/mount_options.conf"))))))

