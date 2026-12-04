#!/usr/bin/env -S guile --no-auto-compile
!#
;;; rescue-chroot.sh — mount the Guix storage topology and enter a rescue chroot.
;;; Documentation: docs/operations/rescue-chroot.md.

(use-modules (ice-9 ftw)
             (ice-9 rdelim)
             (ice-9 regex)
             (ice-9 textual-ports)
             (srfi srfi-1)
             (srfi srfi-13))

(define execute? #f)
(define go? #f)
(define force? #f)
(define info-scm (getenv "INFO_SCM"))
(define luks-uuid #f)
(define luks-mapper #f)
(define btrfs-device #f)
(define esp-uuid #f)
(define swap-uuid #f)
(define repo-in-data #f)
(define btrfs-options #f)
(define subvolume-mounts '())
(define data-subvolume #f)

(define (log message)
  (format #t "[rescue] ~a~%" message))

(define (warn message)
  (format (current-error-port) "[rescue][!] ~a~%" message))

(define (die message)
  (throw 'rescue-error message))

(define (command-path name)
  (or (search-path (string-split (or (getenv "PATH") "") #\:) name)
      (die (format #f "缺少依赖: ~a" name))))

(define (quiet-status command . args)
  (let ([null (open-output-file "/dev/null")])
    (dynamic-wind
      (const #f)
      (lambda ()
        (parameterize ((current-output-port null)
                      (current-error-port null))
          (catch #t
            (lambda () (apply system* command args))
            (lambda _ 127))))
      (lambda () (close-port null)))))

(define (capture command . args)
  (let ([null (open-output-file "/dev/null")])
    (dynamic-wind
      (const #f)
      (lambda ()
        (parameterize ((current-error-port null))
          (catch #t
            (lambda ()
              (let ([port (apply open-pipe* OPEN_READ command args)])
                (let ([text (get-string-all port)]
                      [status (close-pipe port)])
                  (and (zero? status) text))))
            (lambda _ #f))))
      (lambda () (close-port null)))))

(define (quote-argument value)
  (if (string-match "^[A-Za-z0-9_./:=+,-]+$" value)
      value
      (string-append "'"
                     (string-concatenate
                      (map (lambda (char)
                             (if (char=? char #\')
                                 "'\\''"
                                 (string char)))
                           (string->list value)))
                     "'")))

(define (print-command args)
  (display "  ")
  (display (string-join (map quote-argument args) " "))
  (newline))

(define (run . args)
  (print-command args)
  (when execute?
    (let ([status (catch #t
                    (lambda () (apply system* (car args) (cdr args)))
                    (lambda _ 127))])
      (unless (zero? status)
        (die (format #f "命令失败（退出码 ~a）: ~a" status
                     (string-join (map quote-argument args) " ")))))))

(define (try-run . args)
  (catch #t
    (lambda () (apply system* (car args) (cdr args)))
    (lambda _ 127)))

(define (directory? path)
  (and (file-exists? path) (file-is-directory? path)))

(define (mkdir-p path)
  (unless (or (string=? path "/") (directory? path))
    (let ([parent (dirname path)])
      (unless (or (string=? parent path) (string=? parent "."))
        (mkdir-p parent)))
    (mkdir path #o755)))

(define (read-text path)
  (false-if-exception (call-with-input-file path get-string-all)))

(define (valid-absolute-path? path)
  (let ([parts (and (string-prefix? "/" path)
                    (string-split path #\/))])
    (and parts
         (not (string-contains path "\n"))
         (every (lambda (part) (not (member part '("" "." ".."))))
                (cdr parts)))))

(define (require-target-root path usage)
  (unless (and path (valid-absolute-path? path) (not (string=? path "/")))
    (die usage)))

(define (path-mounted? path)
  (zero? (quiet-status (command-path "findmnt") "-rn" "-M" path)))

(define (scm-value text name)
  (let ([match (string-match
                (format #f "\\(define[[:space:]]+%?~a[[:space:]]+\\\"([^\\\"]*)\\\"\\)"
                        name)
                text)])
    (and match (match:substring match 1))))

(define (scm-pair-value text name)
  ;; 机器档案的 alist 点对：(name . "value")。
  (let ([match (string-match
                (format #f "\\(~a[[:space:]]*\\.[[:space:]]*\\\"([^\\\"]*)\\\"\\)"
                        name)
                text)])
    (and match (match:substring match 1))))

(define (machine-archive-text)
  ;; 分区 UUID 与卷标是机器事实：machines.scm 的 %machine-id 选中的档案里。
  (let* ([base (dirname (dirname (locate-information)))]
         [selector (read-text (string-append base "/machines.scm"))]
         [id (and selector (scm-value selector "machine-id"))])
    (and id (read-text (string-append base "/machines/" id ".scm")))))

(define (scm-subvolumes text)
  (let* ([start (string-contains text "(define %btrfs-subvolumes")]
         [body (and start (substring text start))])
    (unless body (die "未能从 information.scm 找到 %btrfs-subvolumes"))
    (filter-map
     (lambda (line)
       (let ([match (string-match
                     "\\(\\\"([^\\\"]*)\\\"[[:space:]]+\\\"([^\\\"]*)\\\"\\)"
                     line)])
         (and match
              (let ([subvolume (match:substring match 1)]
                    [mountpoint (match:substring match 2)])
                (and (valid-absolute-path? mountpoint)
                     (cons subvolume mountpoint))))))
     (string-split body #\newline))))

(define (locate-information)
  (unless info-scm
    (let* ([script (canonicalize-path (car (command-line)))]
           [script-dir (dirname script)]
           [same-dir (string-append script-dir "/information.scm")]
           [source-dir (string-append script-dir "/../source/information.scm")])
      (set! info-scm (cond [(file-exists? same-dir) same-dir]
                           [(file-exists? source-dir) source-dir]
                           [else #f]))))
  (unless (and info-scm (file-exists? info-scm))
    (die "未找到 information.scm（拓扑单一真源）。请设置 INFO_SCM=<路径>。"))
  (canonicalize-path info-scm))

(define (load-topology)
  (let* ([path (locate-information)]
         [text (read-text path)])
    (unless text (die (format #f "无法读取 information.scm: ~a" path)))
    (set! luks-uuid (scm-value text "luks-uuid"))
    (set! luks-mapper (scm-value text "luks-mapper"))
    (let ([archive (machine-archive-text)])
      (set! esp-uuid (or (scm-value text "esp-uuid")
                         (and archive (scm-pair-value archive "esp-uuid"))))
      (set! swap-uuid (or (scm-value text "swap-uuid")
                          (and archive (scm-pair-value archive "swap-uuid")))))
    (set! btrfs-options (scm-value text "btrfs-mount-opts"))
    (let ([archive (machine-archive-text)])
      (set! repo-in-data (or (scm-value text "repo-in-data")
                             (and archive (scm-pair-value archive "repo-path")))))
    (let ([subvolume (scm-value text "btrfs-subvol-data")])
      (set! data-subvolume (and subvolume (cons subvolume "/data"))))
    (set! subvolume-mounts
          (filter (lambda (entry) (not (string=? (cdr entry) "/home")))
                  (scm-subvolumes text)))
    (unless (every string? (list luks-uuid luks-mapper esp-uuid swap-uuid
                                  btrfs-options repo-in-data))
      (die (format #f "information.scm 与机器档案缺少必要拓扑字段: ~a" path)))
    (unless data-subvolume
      (die "information.scm 缺少 btrfs-subvol-data"))
    (set! btrfs-device (string-append "/dev/mapper/" luks-mapper))
    (log (format #f "拓扑解析自: ~a（分区 UUID 与卷标取自机器档案）" path))))

(define (check-deps)
  (for-each command-path '("cryptsetup" "mount" "umount" "findmnt" "chroot"))
  (unless (search-path (string-split (or (getenv "PATH") "") #\:) "mount.btrfs")
    (warn "缺 mount.btrfs（btrfs-progs），挂载 Btrfs 子卷可能失败。")))

(define (guard-live-host)
  (let ([mounts (or (read-text "/proc/self/mounts") "")])
    (when (or (directory? "/run/current-system")
              (string-contains mounts "subvol=/SYSTEM/Guix/@gnu"))
      (if force?
          (warn "--force 已指定：继续，后果自负。")
          (die "当前主机看起来就是运行中的 Guix 系统，追加 --force 才能继续。")))))

(define (mount-subvolume root entry)
  (let ([subvolume (car entry)] [mountpoint (cdr entry)])
    (if (path-mounted? (string-append root mountpoint))
        (log (format #f "  已挂载，跳过: ~a~a" root mountpoint))
        (begin
          (run "mkdir" "-p" (string-append root mountpoint))
          (run "mount" "-t" "btrfs" "-o"
               (string-append "subvol=" subvolume "," btrfs-options)
               btrfs-device (string-append root mountpoint))))))

(define (choose-etc-mode)
  (let ([out (current-error-port)])
    (format out "~%/etc 重建方式（详见 docs/operations/rescue-chroot.md）:~%")
    (format out "  [1] 方案一: cp -a 当前代 etc 模板~%")
    (format out "  [2] 方案二: 仅提示在 chroot 内手动运行 activate~%")
    (format out "  [s] 跳过~%选择 [1/2/s，回车=1]: ")
    (force-output out))
  (let ([reply (or (read-line) "")])
    (cond [(string=? reply "2") "2"]
          [(member reply '("s" "S")) "s"]
          [else "1"])))

(define (mount-plan root etc-mode)
  (if (file-exists? btrfs-device)
      (log (format #f "1/6 LUKS 已解锁（~a 已存在），跳过 cryptsetup open。" btrfs-device))
      (begin
        (log (format #f "1/6 解密 LUKS（UUID=~a）:" luks-uuid))
        (run "cryptsetup" "open" (string-append "UUID=" luks-uuid) luks-mapper)))
  (log (format #f "2/6 挂载 Btrfs 子卷（label Linux → ~a）:" btrfs-device))
  (for-each (lambda (entry) (mount-subvolume root entry))
            (append subvolume-mounts (list data-subvolume)))
  (log (format #f "3/6 挂载 ESP（UUID=~a → ~a/efi）:" esp-uuid root))
  (if (path-mounted? (string-append root "/efi"))
      (log "  已挂载，跳过。")
      (begin
        (run "mkdir" "-p" (string-append root "/efi"))
        (run "mount" (string-append "UUID=" esp-uuid)
             (string-append root "/efi"))))
  (log "4/6 rbind /dev /proc /sys:")
  (for-each
   (lambda (name)
     (run "mkdir" "-p" (string-append root "/" name))
     (run "mount" "--rbind" (string-append "/" name)
          (string-append root "/" name))
     (run "mount" "--make-rslave" (string-append root "/" name)))
   '("dev" "proc" "sys"))
  (log "5/6 重建 /etc:")
  (cond
   [(string=? etc-mode "1")
    (run "mkdir" "-p" (string-append root "/etc"))
    (run "cp" "-a"
         (string-append root "/var/guix/profiles/system/etc/.")
         (string-append root "/etc/"))]
   [(string=? etc-mode "2")
    (log "  方案二：进入 chroot 后手动执行 /var/guix/profiles/system/activate")]
   [else (log "  跳过，chroot 子命令会直接启动目标 shell。")])
  (log "6/6 网络:")
  (run "cp" "-L" "/etc/resolv.conf" (string-append root "/etc/resolv.conf"))
  (log (format #f "完成。下一步: rescue-chroot.sh chroot ~a（或 --go 直接进）" root)))

(define (sorted-mountpoints)
  (sort (map cdr (append subvolume-mounts (list data-subvolume)))
        (lambda (left right)
          (if (= (string-count left #\/) (string-count right #\/))
              #t
              (> (string-count left #\/) (string-count right #\/))))))

(define (try-umount path description)
  (print-command (list "umount" path))
  (if execute?
      (unless (zero? (try-run "umount" path))
        (warn (format #f "占用: ~a" description)))
      #t))

(define (umount-plan root)
  (log "1/4 撤 rbind:")
  (for-each (lambda (name) (try-umount (string-append root "/" name)
                                       (string-append root "/" name)))
            '("dev" "proc" "sys"))
  (log "2/4 卸载 ESP:")
  (try-umount (string-append root "/efi") (string-append root "/efi"))
  (log "3/4 卸载子卷（按挂载点深度降序，嵌套的先卸）:")
  (for-each (lambda (mountpoint)
              (try-umount (string-append root mountpoint)
                          (string-append root mountpoint)))
            (sorted-mountpoints))
  (log "4/4 关闭 LUKS:")
  (if (file-exists? btrfs-device)
      (begin
        (print-command (list "cryptsetup" "close" luks-mapper))
        (when execute?
          (unless (zero? (try-run "cryptsetup" "close" luks-mapper))
            (warn (format #f "关闭失败: ~a 可能仍被占用。" btrfs-device)))))
      (log (format #f "  ~a 不存在，跳过。" btrfs-device)))
  (log "完成。"))

(define (plan-then-execute title thunk)
  (set! execute? #f)
  (log (format #f "== ~a（dry-run 回显）==" title))
  (thunk)
  (if (or go?
          (begin
            (format #t "[rescue] 输入 yes 继续（其余取消）: ")
            (force-output)
            (string=? (or (read-line) "") "yes")))
      (begin
        (set! execute? #t)
        (log "== 执行 ==")
        (thunk))
      (log "已取消（未做任何改动）。")))

(define (do-mount root)
  (require-target-root root "用法: rescue-chroot.sh mount <目标根挂载点,如 /mnt>")
  (check-deps)
  (guard-live-host)
  (let ([mode (choose-etc-mode)])
    (plan-then-execute (format #f "mount 计划 → ~a" root)
                       (lambda () (mount-plan root mode)))))

(define (resolve-shell root)
  (let ([profile (string-append root "/var/guix/profiles/system/profile/bin/bash")])
    (cond
     [(file-executable? profile) "/var/guix/profiles/system/profile/bin/bash"]
     [else
      (let* ([store (string-append root "/gnu/store")]
             [candidates
              (if (directory? store)
                  (filter-map
                   (lambda (name)
                     (let ([path (string-append store "/" name "/bin/bash")])
                       (and (string-contains name "-bash-")
                            (file-executable? path)
                            (substring path (string-length root)))))
                   (scandir store))
                  '())])
        (and (pair? candidates) (car candidates)))])))

(define (shell-quote value)
  (string-append "'" (string-map (lambda (char)
                                    (if (char=? char #\')
                                        (string "'" #\\ "'" #\\ "'")
                                        (string char)))
                                  value) "'"))

(define (chroot-command root shell)
  (let ([repo (shell-quote repo-in-data)]
        [shell-quoted (shell-quote shell)])
    (string-append
     "export PS1='[RESCUE] \\w \\$ '; "
     "export PATH='/var/guix/profiles/per-user/root/current-guix/bin:$PATH'; "
     "if [ -d " repo " ]; then cd " repo "; fi; "
     "exec " shell-quoted " --login -i")))

(define (do-chroot root)
  (unless (and root (valid-absolute-path? root))
    (die "用法: rescue-chroot.sh chroot <目标根挂载点>"))
  (check-deps)
  (guard-live-host)
  (unless (directory? (string-append root "/gnu/store"))
    (die (format #f "~a/gnu/store 不存在，先运行 mount。" root)))
  (let ([shell (resolve-shell root)])
    (unless shell
      (die (format #f "在 ~a 中找不到可用的 bash。" root)))
    (for-each
     (lambda (name)
       (unless (path-mounted? (string-append root "/" name))
         (warn (format #f "~a/~a 未 rbind，chroot 内网络/设备可能异常。"
                       root name))))
     '("dev" "proc" "sys"))
    (let ([command (list "chroot" root shell "-c" (chroot-command root shell))])
      (if (or go?
              (begin
                (log "(dry-run) 将执行:")
                (print-command command)
                (log (format #f "内层动作: 设 RESCUE 提示符，PATH 加 root 的 current-guix，尽力 cd ~a，进入 login shell。"
                             repo-in-data))
                (format #t "[rescue] 真实进入 chroot？输入 yes 继续: ")
                (force-output)
                (string=? (or (read-line) "") "yes")))
          (begin
            (set! execute? #t)
            (log (format #f "进入 chroot（shell: ~a）。exit 退出返回 live 环境。" shell))
            (apply run command))
          (log "已取消。")))))

(define (do-umount root)
  (require-target-root root "用法: rescue-chroot.sh umount <目标根挂载点>")
  (check-deps)
  (plan-then-execute (format #f "umount 计划 ← ~a（逆序）" root)
                     (lambda () (umount-plan root))))

(define (device-source uuid)
  (capture "readlink" "-f" (string-append "/dev/disk/by-uuid/" uuid)))

(define (do-status)
  (log "== status（只读）==")
  (if (file-exists? btrfs-device)
      (log (format #f "LUKS: 已解锁 → ~a" btrfs-device))
      (log (format #f "LUKS: 未解锁（无 ~a）" btrfs-device)))
  (let ([source (device-source luks-uuid)])
    (if source
        (log (format #f "LUKS 分区（~a）: ~a" luks-uuid (string-trim-both source)))
        (log (format #f "LUKS 分区（~a）: 未找到" luks-uuid))))
  (let ([source (device-source swap-uuid)])
    (when source
      (log (format #f "swap 分区（~a，休眠用，勿格式化）: ~a"
                   swap-uuid (string-trim-both source)))))
  (when (string-contains (or (read-text "/proc/self/mounts") "")
                         "subvol=/SYSTEM/Guix/@gnu")
    (warn "检测到 @gnu 已挂载，mount/chroot 需要 --force 才会放行。"))
  (for-each
   (lambda (line)
     (let ([field (find (lambda (item) (string-prefix? "subvol=" item))
                        (string-tokenize line))])
       (when field (log (string-append "本机已挂子卷: " field)))))
   (string-split (or (read-text "/proc/self/mounts") "") #\newline))
  (let ([esp (capture "findmnt" "-rno" "TARGET" "-S"
                       (string-append "UUID=" esp-uuid))])
    (if esp
        (log (format #f "ESP（~a）已挂载于: ~a" esp-uuid (string-trim-both esp)))
        (log (format #f "ESP（~a）: 未挂载" esp-uuid))))
  (for-each
   (lambda (path)
     (let ([profile (string-append path "/profiles/system")])
       (when (file-exists? profile)
         (log (format #f "system 代链 ~a -> ~a" profile
                      (or (capture "readlink" profile) ""))))))
   '("/var/guix" "/mnt/var/guix"))
  (when (directory? "/mnt/gnu/store")
    (log "/mnt 已含 /gnu/store，目标根可用，可执行 chroot 子命令。")))

(define (usage)
  (display "用法: rescue-chroot.sh [--go] [--force] <子命令> [参数]\n\n子命令:\n  status            只读查看当前解锁/挂载状态\n  mount <MNT>       解密 LUKS、挂载 Btrfs 子卷、ESP、rbind 系统目录\n  chroot <MNT>      进入目标根的 store bash\n  umount <MNT>      逆序卸载全部挂载并关闭 LUKS\n  help              本帮助\n\n选项:\n  --go              真实执行（默认 dry-run，确认后执行）\n  --force           允许在运行中的 Guix 主机上继续\n\n拓扑运行时解析自 source/information.scm，可用 INFO_SCM 覆盖路径。\n手册: docs/operations/rescue-chroot.md\n"))

(define (parse-args args)
  (let loop ([rest args] [command #f] [positionals '()])
    (if (null? rest)
        (values command (reverse positionals))
        (let ([arg (car rest)])
          (cond
           [(string=? arg "--go") (set! go? #t) (loop (cdr rest) command positionals)]
           [(string=? arg "--force") (set! force? #t) (loop (cdr rest) command positionals)]
           [(member arg '("-h" "--help" "help")) (usage) (exit 0)]
           [(string-prefix? "-" arg) (die (format #f "未知选项: ~a" arg))]
           [command (loop (cdr rest) command (cons arg positionals))]
           [else (loop (cdr rest) arg positionals)])))))

(define (main)
  (call-with-values (lambda () (parse-args (cdr (command-line))))
    (lambda (command positionals)
      (load-topology)
      (cond
       [(string=? (or command "") "status") (do-status)]
       [(string=? command "mount") (do-mount (car (append positionals '(#f))))]
       [(string=? command "chroot") (do-chroot (car (append positionals '(#f))))]
       [(string=? command "umount") (do-umount (car (append positionals '(#f))))]
       [else (die (format #f "未知子命令: ~a（见 help）" command))]))))

(catch 'rescue-error
  main
  (lambda (_ message)
    (warn message)
    (exit 1)))
