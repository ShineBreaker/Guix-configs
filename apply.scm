#!/bin/sh
exec guile --no-auto-compile -e main -s "$0" "$@"
!#

;; 部署入口
;; 系统和 Home 的兜底入口；没有 guix-center 或它出故障时的部署与频道刷新入口；容错原语集中在下方原语区
(use-modules (ice-9 ftw) (ice-9 match) (ice-9 popen) (ice-9 rdelim) (ice-9 regex) (ice-9 textual-ports) (srfi srfi-1))

;; 系统标志
;; 此机器不走 kexec，以免 elogind 重启时挂住
(define system-flags '("--allow-downgrades" "--fallback" "--no-kexec"))
(define home-flags '("--allow-downgrades" "--fallback"))
(define build-flags '("--fallback"))

;; 重试预算
;; 构建与刷新的预算分开：刷新时 git-cli-error 是退出码 128，不能按信号分支丢弃
(define build-attempts 5)
(define update-attempts 3)
(define retry-delay 30)

;; 确认开关
;; 提权命令执行前要求人工确认；-y/--yes 或 --print 跳过
(define assume-yes? (make-parameter #f))

(define (fail message . args)
  (apply format (current-error-port) (string-append "apply.scm: " message "~%") args)
  (exit 1))

(define (usage port)
  (display "用法：./apply.scm [--print] [-y|--yes] 命令
  build [system|home]    构建，不激活（默认 system）；失败最多重试 5 次
  dry-run [system|home]  让 Guix 预估构建，不激活；失败最多重试 5 次
  reconfigure           修剪旧系统世代并应用系统配置（含内嵌 Home）
  home                  以当前用户应用 home.scm
  init /mnt             安装到已挂载的 /mnt，不分区、不格式化
  update [FILE]         用 FILE（默认 channels.scm）刷新频道，原子写回 channel.lock
  check-lock            检查 channel.lock，不启动 Guix
  --print               只列出参数，不启动命令
  -y, --yes             跳过提权命令的人工确认
所有操作读取 channel.lock；缺失时优先从对应的 Git 提交恢复。
reconfigure 与 init 需要 root，执行前逐条打印完整 argv 并要求 y/N 确认。
" port))

(define (regular? path)
  (and (file-exists? path) (eq? 'regular (stat:type (stat path)))))

;; 锁形状校验
;; 只读 describe -f channels 的数据形状；空锁、仅锁分支或截断产物不可复现，不得回退
(define (pinned-channel? entry)
  (match entry
    (('channel fields ...)
     (match (filter (match-lambda (('commit . _) #t) (_ #f)) fields)
       (((_ (? string? rev))) (string-match "^[0-9a-fA-F]{40}$" rev))
       (_ #f)))
    (_ #f)))

(define (require-lock)
  (let ((path "channel.lock"))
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
      (fail "~a 不是固定每个频道提交的锁；请核对 guix describe 的输出。" path))
    path))

;; 中断标志
;; 置位 handler 兼解除阻塞；子进程另行恢复 SIG_DFL，否则忽略属性跨 exec 继承，整条链免疫 Ctrl+C
(define interrupted? #f)
(sigaction SIGINT (lambda (sig) (set! interrupted? #t)))

;; 子进程执行
;; 替代 system*，返回 waitpid 状态字；exec 前恢复 SIGINT/SIGQUIT 默认行为，Ctrl+C 才能穿到 guix
(define (run-child argv)
  (let ((pid (primitive-fork)))
    (if (= pid 0)
        (begin
          (sigaction SIGINT SIG_DFL)
          (sigaction SIGQUIT SIG_DFL)
          (catch #t
            (lambda () (apply execlp (car argv) argv))
            (lambda args
              (format (current-error-port) "apply.scm: 无法执行 ~a~%" (car argv))
              (primitive-exit 127))))
        (cdr (waitpid pid)))))

;; 中断检查
;; 按过 Ctrl+C 就以 130 退出；handler 只置位，好让原子写与管道收尾走完
(define (exit-if-interrupted!)
  (when interrupted? (exit 130)))

;; 原子写文件
;; rename 覆盖保证目标绝不停留在写一半，channel.lock 用它
(define (write-file-atomically file thunk)
  (let* ((template (string-append file ".XXXXXX"))
         (port (mkstemp! template)))
    (with-throw-handler #t
      (lambda ()
        (thunk port)
        (force-output port)
        (close-port port)
        (rename-file template file))
      (lambda _
        (false-if-exception (delete-file template))
        (false-if-exception (close-port port))))))

(define (shell-quote string)
  (string-append "'" (string-join (string-split string #\') "'\\''") "'"))

(define (shell-command-line command)
  (string-join (map shell-quote command) " "))

;; 人工确认
;; 提权命令执行前确认：stdin 不可读视为取消，绝不默认放行
(define (confirm-or-die! argv)
  (unless (or (assume-yes?))
    (format #t "将以 root 执行:~%  ~s~%确认执行？[y/N] " argv)
    (force-output)
    (let ((reply (read-line (current-input-port))))
      (unless (and (string? reply) (member (string-downcase reply) '("y" "yes")))
        (fail "已取消")))))

;; 统一执行
;; root? 时补 sudo 并确认；attempts>1 时非零退出按 retry-delay 重试，死于信号（#f）直接按 128+信号退出
(define* (run print? lock root? args #:key (attempts 1))
  (let ((argv (append (if (and root? (not (zero? (geteuid)))) '("sudo" "--") '())
                      (list "guix" "time-machine" "-C" lock "--") args)))
    (format #t "~s~%" argv)
    (force-output)
    (unless print?
      (when root? (confirm-or-die! argv))
      ;; 确认提示期间按 Ctrl+C 只置位；在这里补一次检查，回答完即终止。
      (exit-if-interrupted!)
      (let loop ((attempt 1))
        (exit-if-interrupted!)
        (let* ((status (run-child argv))
               (rc (status:exit-val status)))
          ;; 死于信号不可重试：退出码 #f 直接按 128+信号收尾，循环只在普通非零时走
          (cond
           ((and rc (zero? rc)) #t)
           (interrupted? (exit 130))
           ((and rc (< attempt attempts))
            (format (current-error-port)
                    "[warn] 第 ~a 次执行失败（退出码 ~a），~a 秒后重试~%"
                    attempt rc retry-delay)
            (sleep retry-delay)
            (loop (+ attempt 1)))
           (else
            (exit (or rc (+ 128 (or (status:term-sig status) 0)))))))))))

;; 捕获型命令
;; 返回 (cons 退出码 输出)，重试由调用方决定；管道经 shell，Ctrl+C 照常转发
(define (run-capturing command-line)
  (let* ((pipe (open-input-pipe command-line))
         (content (get-string-all pipe)))
    (cons (status:exit-val (close-pipe pipe)) content)))

;; 刷新频道锁
;; 用可变频道定义刷新，describe 输出原子写回 channel.lock；三次都失败则锁保持原样
(define (refresh-channels channels-file lock-file print?)
  (let ((command (shell-command-line
                  (list "guix" "time-machine"
                        (string-append "--channels=" channels-file) "--"
                        "describe" "--format=channels"))))
    (if print?
        (format #t "\t[预演]\t~a~%" command)
        (begin
          ;; 首次刷新要为最新频道构建 Guix，解析与下载阶段可能数分钟无输出。
          (format #t "正在刷新频道（最新频道版本的 Guix 需先构建或下载，可能数分钟）~%")
          (let loop ((attempt 1))
            (let* ((result (run-capturing command))
                   (status (car result)))
              (cond
               ((and status (zero? status))
                (write-file-atomically lock-file
                                       (lambda (port) (display (cdr result) port))))
               (interrupted? (exit 130))
               ((< attempt update-attempts)
                (format (current-error-port)
                        "[warn] 频道刷新第 ~a 次失败（退出码 ~a），~a 秒后重试~%"
                        attempt status retry-delay)
                (sleep retry-delay)
                (exit-if-interrupted!)
                (loop (+ attempt 1)))
               (else
                (unless (or (not (cdr result)) (string-null? (cdr result)))
                  (format (current-error-port) "~a" (cdr result)))
                (fail "频道刷新失败（退出码 ~a，已尝试 ~a 次）：channel.lock 未改动，检查网络或代理后重跑 apply.scm update"
                      status update-attempts)))))))))

(define (entry subsystem)
  (let ((path (if (string=? subsystem "home") "home.scm" "config.scm")))
    (unless (regular? path) (fail "找不到 ~a。请先准备该层的配置。" path))
    path))

;; 世代修剪
;; 世代号不连续；保留最新 20 个，并始终排除 0 与当前系统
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
    (("update" . target)
     (let ((channels-file (match target
                            (() "channels.scm")
                            ((file) file)
                            (_ (fail "update 最多接受一个 channels 文件参数。")))))
       (unless (regular? channels-file) (fail "找不到频道定义 ~a。" channels-file))
       ;; update 生成锁，不要求锁已存在；refresh-channels 原子写回，首次运行即创建
       (refresh-channels channels-file "channel.lock" print?)))
    (((or "build" "dry-run") . target)
     (let ((subsystem (match target
                        (() "system")
                        (((or "system" "home")) (car target))
                        (_ (fail "构建目标只接受 system 或 home。")))))
       (run print? (require-lock) #f
            (append (list subsystem "build" (entry subsystem))
                    (if (string=? (car args) "dry-run") '("--dry-run") '())
                    build-flags)
            #:attempts build-attempts)))
    (("reconfigure")
     (let* ((lock (require-lock)) (scm (entry "system"))
            (stale (stale-generations "/var/guix/profiles" 20)))
       (unless (null? stale)
         (run print? lock #t (list "system" "delete-generations"
                                   (string-join (map number->string stale) ","))))
       (run print? lock #t (append (list "system" "reconfigure" scm) system-flags)
            #:attempts build-attempts)
       (run print? lock #f (list "locate" "--update"))))
    (("init" "/mnt")
     (unless (or print? (mnt-mounted?)) (fail "/mnt 不是挂载点，已中止安装。"))
     (run print? (require-lock) #t (list "system" "init" (entry "system") "/mnt")))
    (("home")
     (run print? (require-lock) #f
          (append (list "home" "reconfigure" (entry "home")) home-flags)
          #:attempts build-attempts))
    (_ (usage (current-error-port)) (exit 2))))

;; 选项分离
;; --print 与 -y/--yes 可任意次序出现在命令之前
(define (split-options args)
  (let loop ((rest args) (print? #f))
    (match rest
      (("--print" . more) (loop more #t))
      (((or "-y" "--yes") . more) (assume-yes? #t) (loop more print?))
      (_ (values print? rest)))))

(define (main argv)
  (chdir (dirname (canonicalize-path (car argv))))
  (call-with-values (lambda () (split-options (cdr argv)))
    (lambda (print? args)
      (dispatch print? args))))
