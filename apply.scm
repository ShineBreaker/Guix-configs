#!/bin/sh
exec guile --no-auto-compile -e main -s "$0" "$@"
!#

;; 系统和 Home 的兜底入口；本机 limine 策略见 docs/scripts/repo/blueprint.md。
(use-modules (ice-9 ftw) (ice-9 match) (ice-9 rdelim) (ice-9 regex) (srfi srfi-1))

;; 此机器不走 kexec，以免 elogind 重启时挂住。
(define system-flags '("--allow-downgrades" "--fallback" "--no-kexec"))
(define home-flags '("--allow-downgrades" "--fallback"))
(define build-flags '("--fallback"))

(define (fail message . args)
  (apply format (current-error-port) (string-append "apply.scm: " message "~%") args)
  (exit 1))

(define (usage port)
  (display "用法：./apply.scm [--print] 命令
  build [system|home]    构建，不激活（默认 system）
  dry-run [system|home]  让 Guix 预估构建，不激活
  reconfigure           修剪旧系统世代并应用系统配置（含内嵌 Home）
  home                  以当前用户应用 home.scm
  init /mnt             安装到已挂载的 /mnt，不分区、不格式化
  check-lock            检查 source/channel.lock，不启动 Guix
  --print               只列出参数，不启动命令
所有操作读取 source/channel.lock；缺失时优先从对应的 Git 提交恢复。
" port))

(define (regular? path)
  (and (file-exists? path) (eq? 'regular (stat:type (stat path)))))

;; 只读 describe -f channels 的数据形状。空锁、仅锁分支或截断的重定向产物
;; 都不是可复现输入，不能回退到当前 guix 或可变的 channels.scm。
(define (pinned-channel? entry)
  (match entry
    (('channel fields ...)
     (match (filter (match-lambda (('commit . _) #t) (_ #f)) fields)
       (((_ (? string? rev))) (string-match "^[0-9a-fA-F]{40}$" rev))
       (_ #f)))
    (_ #f)))

(define (require-lock)
  (let ((path "source/channel.lock"))
    (unless (regular? path)
      (fail "缺少 ~a。请先核实当前频道，用 guix describe -f channels 生成锁。" path))
    (unless (catch 'read-error
              (lambda ()
                (call-with-input-file path
                  (lambda (port)
                    (match (read port)
                      (('list first rest ...)
                       (and (every pinned-channel? (cons first rest)) (eof-object? (read port))))
                      (_ #f)))))
              (lambda _ #f))
      (fail "~a 不是固定每个频道提交的锁；请核对 guix describe -f channels 的输出。" path))
    path))

;; 明确列为参数，不经 shell 拼接。预演在 system* 前返回，包括 sudo。
(define (run print? lock root? . args)
  (let ((argv (append (if (and root? (not (zero? (geteuid)))) '("sudo" "--") '())
                      (list "guix" "time-machine" "-C" lock "--") args)))
    (format #t "~s~%" argv)
    (force-output)
    (unless print?
      (let ((status (apply system* argv)))
        (unless (zero? status)
          (exit (or (status:exit-val status) (+ 128 (status:term-sig status)))))))))

(define (entry subsystem)
  (let ((path (if (string=? subsystem "home") "home.scm" "config.scm")))
    (unless (regular? path) (fail "找不到 ~a。请先准备该层的配置。" path))
    path))

;; 世代号并不连续；保留最新 20 个，并始终排除 0 与当前系统。
(define (stale-generations directory keep)
  (define (number-of name)
    (and=> (string-match "^system-([0-9]+)-link$" name)
           (lambda (m) (string->number (match:substring m 1)))))
  (let* ((numbers (sort (filter-map number-of (scandir directory)) >))
         (outdated (drop numbers (min keep (length numbers)))))
    (if (null? outdated) '()
        (let ((current (number-of (basename (readlink (string-append directory "/system"))))))
          (unless (and current (member current numbers)) (fail "无法确认当前系统世代，已中止。"))
          (reverse (remove (lambda (n) (or (zero? n) (= current n))) outdated))))))

(define (mnt-mounted?)
  (call-with-input-file "/proc/self/mountinfo"
    (lambda (port)
      (let loop ((line (read-line port)))
        (and (not (eof-object? line))
             (or (equal? "/mnt" (list-ref (string-split line #\space) 4))
                 (loop (read-line port))))))))

(define (dispatch print? args)
  (match args
    (("check-lock") (require-lock))
    (((or "build" "dry-run") . target)
     (let ((subsystem (match target
                        (() "system")
                        (((or "system" "home")) (car target))
                        (_ (fail "构建目标只接受 system 或 home。")))))
       (apply run print? (require-lock) #f subsystem "build" (entry subsystem)
              (append (if (string=? (car args) "dry-run") '("--dry-run") '()) build-flags))))
    (("reconfigure")
     (let* ((lock (require-lock)) (scm (entry "system"))
            (stale (stale-generations "/var/guix/profiles" 20)))
       (unless (null? stale)
         (run print? lock #t "system" "delete-generations" (string-join (map number->string stale) ",")))
       (apply run print? lock #t "system" "reconfigure" scm system-flags)
       (run print? lock #f "locate" "--update")))
    (("init" "/mnt")
     (unless (or print? (mnt-mounted?)) (fail "/mnt 不是挂载点，已中止安装。"))
     (run print? (require-lock) #t "system" "init" (entry "system") "/mnt"))
    (("home")
     (apply run print? (require-lock) #f "home" "reconfigure" (entry "home") home-flags))
    (_ (usage (current-error-port)) (exit 2))))

(define (main argv)
  (chdir (dirname (canonicalize-path (car argv))))
  (match (cdr argv)
    (("--help") (usage (current-output-port)))
    (("--print" . args) (dispatch #t args))
    (args (dispatch #f args))))
