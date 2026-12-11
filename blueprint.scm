;;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;;
;;; SPDX-License-Identifier: MIT

;; blueprint.scm — blue 任务运行器（Guix-configs 项目主入口）
;; 结构地图、管线与设计理由：docs/scripts/repo/blueprint.md

(use-modules (blue build)
             (blue states)
             (blue types)
             (blue types blueprint)
             (blue types command)
             (blue subprocess)
             (guix utils)
             (guix build utils)
             (ice-9 ftw)
             ;; ~{ ~} 迭代指令需要完整版 format，core 的 simple-format 不支持
             (ice-9 format)
             (ice-9 match)
             (ice-9 popen)
             (ice-9 rdelim)
             (ice-9 regex)
             (ice-9 textual-ports)
             (srfi srfi-1)
             (srfi srfi-13)
             (srfi srfi-19)
             (srfi srfi-26))

;; --- 路径常量 ---

;; 仓库根目录
;; 取决于运行 blue 时的工作目录，须在仓库根运行 blue
(define %repo-root    (getcwd))
(define %home-dir     (getenv "HOME"))
(define %tmp-dir      (string-append %repo-root "/tmp"))           ; update-channels.scm 等中间产物
(define %channel-scm  (string-append %repo-root "/channels.scm"))        ; 频道定义（可变分支）
(define %channel-lock (string-append %repo-root "/channel.lock"))        ; 频道锁（固定 commit）
(define %stow-dir     (string-append %repo-root "/dotfiles/mutable"))
(define %tools-dir    (string-append %repo-root "/tools"))         ; 外置脚本与 elisp

;; --- 子进程执行 ---

;; 子进程失败出口
;; 用 primitive-exit 而非 error：失败属预期内，backtrace 无诊断价值
(define (%subprocess-fail! status message)
  (format (current-error-port) "~a~%" message)
  (primitive-exit (or status 1)))

;; 预演打印
;; dry-run 预演格式；需手动短路管道命令的调用方（如 update）共用
(define (%print-preview command)
  (match command
    [(program . args)
     (format #t "\t[预演]\t~a ~{~a ~}~%" program args)]))

;; 子进程启动
;; 唯一启动子进程处；--dry-run 只打印，#:real? #t 强制真跑
(define* (%run command #:key real?)
  (if (and (dry-build?) (not real?))
      (begin (%print-preview command) #t)
      (match command
        [(program . args)
         ;; stdin 须显式转发，否则 apply.scm 的 y/N 确认与 sudo 密码提示读不到输入
         (let ([status (popen program args #:input (current-input-port))])
           (unless (zero? status)
             ;; popen 返回原始 wait status，须先解包，否则低 8 位截断后失败也报 0
             (%subprocess-fail! (status:exit-val status)
                                (format #f "命令执行失败 (~a): ~s" status command)))
           #t)])))

;; 软失败运行
;; 返回退出码而不终止 blue，供子模块容错循环用（离线不挡 update）
(define* (%run/soft command #:key real?)
  (if (and (dry-build?) (not real?))
      (begin (%print-preview command) 0)
      (match command
        [(program . args)
         (status:exit-val (popen program args #:input (current-input-port)))])))

(define (nonzero? n) (not (zero? n)))

;; guix 命令
;; 须经 time-machine 固定到 channel.lock，否则构建不可复现
(define* (%guix-command args #:key (channels %channel-lock))
  `("guix" "time-machine"
    ,(string-append "--channels=" channels) "--"
    ,@args))

(define* (%guix args #:key sudo?)
  (let ([command (%guix-command args)])
    (%run (if sudo? (cons "sudo" command) command))))


;; --- 文件与管道 I/O ---

;; 原子写文件
;; rename 覆盖保证目标不停在写一半；structor 重写 AGENTS.md 用
(define (%write-file-atomically file thunk)
  (let* ([template (string-append file ".XXXXXX")]
         [port (mkstemp! template)])
    (with-throw-handler #t
      (lambda ()
        (thunk port)
        (force-output port)
        (close-port port)
        (rename-file template file))
      (lambda _
        (false-if-exception (delete-file template))
        (false-if-exception (close-port port))))))

(define (%shell-quote string)
  (string-append "'" (string-join (string-split string #\') "'\\''") "'"))

(define (%shell-command command)
  (string-join (map %shell-quote command) " "))

;; 管道读取行
;; 不经 %run，dry-run 也真跑须只读；默认忽略退出码，#:check? #t 时非 0 即失败
(define* (%pipe->lines command #:key check?)
  (let* ([pipe (open-input-pipe command)]
         [lines (let loop ([acc '()])
                  (let ([line (read-line pipe)])
                    (if (eof-object? line)
                        (reverse acc)
                        (loop (cons line acc)))))]
         [status (status:exit-val (close-pipe pipe))])
    (when (and check? (not (zero? status)))
      (%subprocess-fail! status
                         (format #f "命令执行失败 (~a): ~a" status command)))
    lines))



;; --- 密钥扫描 ---

(define %secret-exts
  '("*.conf" "*.toml" "*.yaml" "*.yml" "*.json" "*.ini" "*.cfg"
    "*.gitconfig" "*.scm" "*.fish" "*.el" "*.env" "*.netrc" "*.properties"))

(define %secret-exclude-dirs
  '(".git" ".agents" "node_modules" "tmp" ".blue-store"))

;; 密钥模式表
;; (显示名 . 正则)；secret-scan 额外参数以 user-pattern 名追加
(define %secret-patterns
  '(("github-pat" . "ghp_[A-Za-z0-9]{36}")
    ("github-oauth" . "gho_[A-Za-z0-9]{36}")
    ("github-user" . "ghu_[A-Za-z0-9]{36}")
    ("github-server" . "ghs_[A-Za-z0-9]{36}")
    ("github-refresh" . "ghr_[A-Za-z0-9]{36}")
    ("openai" . "sk-[A-Za-z0-9]{20,}")
    ("anthropic" . "sk-ant-[A-Za-z0-9-]{20,}")
    ("openrouter" . "sk-or-[A-Za-z0-9-]{20,}")
    ("xai" . "xai-[A-Za-z0-9]{20,}")
    ("google-api" . "AIza[A-Za-z0-9_-]{35}")
    ("aws-access-key" . "AKIA[0-9A-Z]{16}")
    ("gitlab" . "glpat-[A-Za-z0-9_-]{20,}")
    ("slack" . "xox[bpars]-[A-Za-z0-9-]{10,}")
    ("private-key" . "-----BEGIN (RSA |EC |DSA |OPENSSH |PGP )?PRIVATE KEY-----")
    ("oauth-token" . "oauth_token[[:space:]]*[:=][[:space:]]*[\"']?[A-Za-z0-9_-]{16,}")
    ("api-key" . "api[_-]key[[:space:]]*[:=][[:space:]]*[\"']?[A-Za-z0-9_-]{16,}")
    ("access-token" . "access_token[[:space:]]*[:=][[:space:]]*[\"']?[A-Za-z0-9_-]{16,}")
    ("password" . "password[[:space:]]*[:=][[:space:]]*[\"'][^\"']{8,}[\"']")))

(define (%secret-grep-options flags)
  (string-append
   flags " "
   (string-join
    (append
     (map (lambda (ext) (%shell-quote (string-append "--include=" ext)))
          %secret-exts)
     (map (lambda (dir) (%shell-quote (string-append "--exclude-dir=" dir)))
          %secret-exclude-dirs))
    " ")))

;; 统计文件数
;; 仅用于扫描结束后的提示信息
(define (%secret-count-files dir)
  (let ([lines (%pipe->lines
                (string-append (%secret-grep-options "grep -rIl")
                               " -e '.' " (%shell-quote dir)
                               " 2>/dev/null | wc -l"))])
    (if (null? lines)
        0
        (or (string->number (string-trim-both (first lines))) 0))))

;; 扫描密钥
;; grep 命中即疑似；fail? 为真且有命中时 error（CI 卡点），否则打 [HINT]/[WARN] 并返回 #t
(define (scan-secrets dir fail? extra-patterns)
  (let ([patterns (append %secret-patterns
                          (map (cut cons "user-pattern" <>)
                               extra-patterns))]
        [found 0]
        [file-count (%secret-count-files dir)])
    (for-each
     (match-lambda
       [(name . pattern)
        (for-each
         (lambda (raw)
           (match (string-match "^([^:]+):([0-9]+):(.*)$" raw)
             [#f #f]
             [m (let ([path (match:substring m 1)])
                  ;; 只报小于 1MB 的文件，避免误报二进制/大文件
                  (when (< (stat:size (stat path)) 1048576)
                    (let ([content (match:substring m 3)])
                      (format #t "[HINT] ~a:~a:~a:~a~%"
                              path (match:substring m 2) name
                              (if (> (string-length content) 80)
                                  (substring content 0 80)
                                  content))
                      (set! found (+ found 1)))))]))
         (%pipe->lines
          (string-append (%secret-grep-options "grep -HrnIE")
                         " -e " (%shell-quote pattern)
                         " " (%shell-quote dir) " 2>/dev/null")))])
     patterns)
    (cond
     [(zero? found)
      (format #t "[OK] 未发现密钥，已扫描 ~a 个文件~%" file-count)
      #t]
     [fail?
      (error (format #f "密钥扫描: 发现 ~a 处密钥" found))]
     [else
      (format #t "[WARN] 密钥扫描: 发现 ~a 处疑似密钥~%" found)
      #t])))

;; --- 目录树生成器 ---

;; 目录树标记
;; 标记对之间内容由本节生成；可见性由 git ls-files 驱动，细节见 docs/scripts/repo/blueprint.md
(define %structor-marker-end "<!-- /structor -->")

;; 深度标记正则
;; Guile ERE 中 ( ) 是分组符号而非字面括号，无需反斜杠转义
(define %structor-depth-regex
  (make-regexp
   "<!--[[:space:]]*structor:begin([[:space:]]+depth[[:space:]]*=[[:space:]]*([0-9]+))?[[:space:]]*-->"))

(define (%structor-targets)
  (filter-map
   (lambda (path)
     (and (file-exists? path)
          (not (string-contains path "/.git/"))
          (not (string-contains path "/disable/"))
          (not (string-contains path "/tmp/"))
          (not (string-contains path "/.blue-store/"))
          (not (string-contains path "/.agents/"))
          (substring path (string-length %repo-root))))
   (find-files %repo-root "(^|/)(AGENTS|README)\\.md$")))

;; 硬跳文件
;; git 管不到的跳过项：AGENTS.md（树所在文件不能列自己）与可能被跟踪的 *.swp
(define (%structor-skip? name)
  (or (member name '("." ".." "AGENTS.md"))
      (string-suffix? ".swp" name)))

;; git 可见路径
;; 相对 scope 的 git 可见路径列表；非 0 退出（非 git 仓库）即 error
(define (%structor-git-visible-paths scope)
  (%pipe->lines
   (%shell-command
    `("git" "-C" ,scope "ls-files" "--cached" "--others" "--exclude-standard"))
   #:check? #t))

(define (%structor-visible? rel visible)
  (let ([prefix (string-append rel "/")])
    (any (lambda (p) (or (string=? p rel) (string-prefix? prefix p))) visible)))

;; 列目录子项
;; 返回 ((is-dir? . name) ...)，目录在前各自字母序；rel-of 把 name 译成相对 scope 的路径
(define (%structor-children dir visible rel-of)
  (let* ([entries
          (map (lambda (name)
                 (cons (file-is-directory? (string-append dir "/" name)) name))
               (sort (filter (lambda (name)
                               (%structor-visible? (rel-of name) visible))
                             (scandir dir (negate %structor-skip?)))
                     string<?))]
         [dirs (filter car entries)]
         [files (filter (compose not car) entries)])
    (append dirs files)))

(define (%structor-render dir visible max-depth depth prefix rel-of)
  (let* ([entries (%structor-children dir visible rel-of)]
         [count (length entries)])
    (let loop ([index 0] [lines '()])
      (if (>= index count)
          (reverse lines)
          (let* ([entry (list-ref entries index)]
                 [name (cdr entry)]
                 [last? (= (+ index 1) count)]
                 [line (string-append prefix
                                      (if last? "└── " "├── ")
                                      name
                                      (if (car entry) "/" ""))]
                 [children (if (and (car entry) (< (+ depth 1) max-depth))
                               (%structor-render
                                (string-append dir "/" name)
                                visible max-depth (+ depth 1)
                                (string-append prefix (if last? "    " "│   "))
                                (lambda (n)
                                  (rel-of (string-append name "/" n))))
                               '())])
            (loop (+ index 1)
                  (append (reverse children) (cons line lines))))))))

;; 仓库根名称
;; scope 为仓库根时 dir 形如 <repo>/.，basename 得 "."，须退一阶取仓库名
(define (%structor-root-label dir)
  (let ([base (basename dir)])
    (if (string=? base ".")
        (basename (dirname dir))
        base)))

(define (%structor-tree dir visible depth)
  (cons (string-append (%structor-root-label dir) "/")
        (%structor-render dir visible depth 0 "" identity)))

;; 解析标记深度
;; 返回第一个 begin 标记的 depth；无标记或无参数返回 #f
(define (%structor-parse-depth content)
  (let loop ([lines (string-split content #\newline)])
    (match lines
      [() #f]
      [(line . rest)
       (let ([m (regexp-exec %structor-depth-regex (string-trim-both line))])
         (if m
             (let ([d (match:substring m 2)])
               (and d (string->number d)))
             (loop rest)))])))

;; 替换标记段
;; 没找到标记返回 #f；begin 行用 regex（兼容 depth=N），end 行精确匹配
(define (%replace-structor-block content replacement)
  (let loop ([lines (string-split content #\newline)]
             [out '()]
             [state 'normal]
             [changed? #f])
    (match lines
      [()
       (and changed? (string-join (reverse out) "\n"))]
      [(line . rest)
       (cond
        ;; 进入标记：替换段塞入输出，切到 in-block
        [(and (eq? state 'normal)
              (regexp-exec %structor-depth-regex (string-trim-both line)))
         (loop rest (append (reverse replacement) out) 'in-block #t)]
        ;; 离开标记：切回 normal（标记行本身也被丢弃，由 replacement 重写）
        [(and (eq? state 'in-block)
              (string=? (string-trim-both line) %structor-marker-end))
         (loop rest out 'normal changed?)]
        [(eq? state 'normal)
         (loop rest (cons line out) state changed?)]
        [else
         (loop rest out state changed?)])])))

;; 刷新目录树
;; depth 是全局回退；标记内 depth=N（%structor-parse-depth）优先
(define* (run-structor targets #:key (depth 4) dry?)
  (for-each
   (lambda (rel-path)
     (let* ([file (string-append %repo-root "/" rel-path)]
            [dir (string-append %repo-root "/" (dirname rel-path))])
       (when (file-exists? file)
         (let* ([content (call-with-input-file file get-string-all)]
                [doc-depth (%structor-parse-depth content)]
                [eff-depth (or doc-depth depth)]
                [visible (%structor-git-visible-paths dir)])
           (let* ([replacement
                   (append
                    (list (format #f "<!-- structor:begin depth=~a -->" eff-depth)
                          ""
                          "<!-- 此树形目录由 structor 自动生成，请勿手动编辑。 -->"
                          ""
                          "```")
                    (%structor-tree dir visible eff-depth)
                    (list "```" "" %structor-marker-end))]
                  [new-content (%replace-structor-block content replacement)])
             (if new-content
                 (begin
                   (format #t "[~a] ~a (scan=~a depth=~a~a)~%"
                           (if dry? "DRY" "WRITE") rel-path
                           (dirname rel-path) eff-depth
                           (if doc-depth " ←doc" ""))
                   (if dry?
                       (display new-content)
                       (%write-file-atomically
                        file
                        (lambda (port) (display new-content port)))))
                 (format #t " 跳过 ~a（无 structor 标记）~%" rel-path)))))))
   targets))

;; --- GNU Stow 包装 ---

;; 枚举跳过名
;; 枚举包时跳过的元目录；无标记目录只作分组下钻，故只剩 .git（避免 scandir 巨大对象库）
(define %stow-meta-names '("." ".." ".git"))

(define (%stow-flag mode)
  (case (string->symbol mode)
    [(adopt) "--adopt"]
    [(restow) "--restow"]
    [(delete) "--delete"]
    [else ""]))

(define (%stow-verb mode)
  (case (string->symbol mode)
    [(adopt) "收养"]
    [(restow) "重建"]
    [(delete) "撤销"]
    [else "部署"]))

;; 折叠标记
;; 包目录下放 .stow-folding 即整目录折叠；默认 --no-folding 保护运行时产物
(define %stow-folding-marker ".stow-folding")

(define (%stow-folding? pkg)
  (file-exists? (string-append %stow-dir "/" pkg "/" %stow-folding-marker)))

;; 包声明标记
;; 包目录下放 .stow-package 即声明为包（stow-all 枚举依据，显式包名不受限）
(define %stow-package-marker ".stow-package")

;; 拆分包名
;; "group/pkg" 拆成 (stow-dir . 一级包名)；stow 只收一级包名，不保证接受斜杠
(define (%stow-split-pkg pkg)
  (match (string-rindex pkg #\/)
    [#f (cons %stow-dir pkg)]
    [i (cons (string-append %stow-dir "/" (substring pkg 0 i))
             (substring pkg (+ i 1) (string-length pkg)))]))

;; 部署单个包
;; --ignore 始终带上，标记文件本身永不部署到 $HOME（同名标记会冲突）
(define (%stow-package pkg mode home)
  (let ([pkg-dir (string-append %stow-dir "/" pkg)])
    (unless (file-exists? pkg-dir)
      (error (format #f "stow 包不存在: ~a" pkg-dir)))
    (let* ([split (%stow-split-pkg pkg)]
           [folding? (%stow-folding? pkg)]
           [flag (%stow-flag mode)])
      (format #t "[~a] ~a -> ~a (~a)~%"
              (%stow-verb mode) pkg home
              (if folding? "folding" "no-folding"))
      (%run `("stow"
              "--ignore=\\.stow-(folding|package)$"
              ,@(if folding? '() (list "--no-folding"))
              ,(string-append "--dir=" (car split))
              ,(string-append "--target=" home)
              ,@(if (string=? flag "") '() (list flag))
              ,(cdr split))))))

;; 包身份判据
;; 唯一判据是显式标记，不启发式（启发式会被 dot 杂物误触发）
(define (%stow-package-dir? path)
  (file-exists? (string-append path "/" %stow-package-marker)))

;; 枚举全部包
;; 含一层分组目录内的包（分组是无标记目录，下钻找带标记子包）
(define (%stow-list-packages)
  (sort
   (append-map
    (lambda (name)
      (let ([path (string-append %stow-dir "/" name)])
        (cond [(or (member name %stow-meta-names)
                   (not (file-is-directory? path)))
               '()]
              [(%stow-package-dir? path) (list name)]
              [else
               (filter-map
                (lambda (sub)
                  (let ([sub-path (string-append path "/" sub)])
                    (and (not (member sub %stow-meta-names))
                         (file-is-directory? sub-path)
                         (%stow-package-dir? sub-path)
                         (string-append name "/" sub))))
                (or (scandir path) '()))])))
    (or (scandir %stow-dir) '()))
   string<?))

;; 解析 stow 参数
;; 返回 ((mode . "adopt"|"restow"|"delete"|"stow") (packages . (...)))
(define (parse-stow-args args)
  (let loop ([rest args] [mode "stow"] [packages '()])
    (match rest
      [()
       `((mode . ,mode) (packages . ,packages))]
      [("--adopt" . rest)
       (loop rest "adopt" packages)]
      [("--restow" . rest)
       (loop rest "restow" packages)]
      [("--delete" . rest)
       (loop rest "delete" packages)]
      [(pkg . rest)
       (loop rest mode (append packages (list pkg)))])))

;; --- 命令定义 ---

;; 命令过程探测
;; blue 0.0.0-20 用 command-procedure getter，0.0.0-21 起命令对象可直接应用，加载时探测一次
(define %command-procedure
  (catch #t
    (lambda ()
      (module-ref (resolve-module '(blue types command)) 'command-procedure))
    (lambda _
      #f)))

(define (%call-command command arguments)
  (if %command-procedure
      ((%command-procedure command) arguments)
      (command arguments)))

;; --- 部署 ---

;; 应用命令参数
;; --print 进入与实际部署相同的参数检查，只打印最终 argv，不构建或提权
(define (%apply-command . args)
  (append (list (string-append %repo-root "/apply.scm"))
          (if (dry-build?) '("--print") '()) args))

(define-command (rebuild-command arguments)
  ((invoke "rebuild")
   (category 'deployment)
   (synopsis "应用 Guix System 配置")
   (help "用 apply.scm 应用 config.scm（含内嵌 Home）。--dry-run 只列出命令。"))
  (%run (%apply-command "reconfigure") #:real? #t))

(define-command (prebuild-command arguments)
  ((invoke "prebuild")
   (category 'deployment)
   (synopsis "只构建系统，不激活")
   (help "构建 config.scm；构建重试由 apply.scm 负责（最多 5 次，间隔 30 秒）。"))
  (%run (%apply-command "build") #:real? #t))

(define-command (home-command arguments)
  ((invoke "home")
   (category 'deployment)
   (synopsis "应用 Guix Home 配置")
   (help "以当前用户应用 home.scm，不提权。"))
  (%run (%apply-command "home") #:real? #t))

(define-command (init-command arguments)
  ((invoke "init")
   (category 'deployment)
   (synopsis "将系统配置安装到 /mnt")
   (help "仅当 /mnt 是目标盘挂载点时执行。--dry-run 只打印参数。"))
  (%run (%apply-command "init" "/mnt") #:real? #t))

;; ISO 变体表
;; ISO 完全属于本仓库，两个独立的操作系统声明不与主机装配链混用
(define %images '("desktop" "minimal"))

(define (images-from-arguments arguments)
  (if (null? arguments)
      %images
      (begin
        ;; 打错变体名会使 filter 得空表而零构建、不报错、退出 0，故显式校验并给出可选值
        (for-each (lambda (arg)
                    (unless (member arg %images)
                      (error "未知的 ISO 变体（可选：desktop minimal）" arg)))
                  arguments)
        ;; 按 %images 的顺序取交集，重复参数只构建一次。
        (filter (lambda (image) (member image arguments)) %images))))

;; ISO 文件名
;; 不含路径：<prefix>-<variant>-<YYYYMMDD>.<arch>.iso
(define (%live-iso-filename variant)
  (format #f "~a-~a-~a.~a.iso"
          "jeans" variant
          (date->string (current-date) "~Y~m~d")
          (%current-system)))

;; 构建 ISO
;; 输出目录由 build-image.scm 在成功构建后创建，预演不创建产物
(define-command (build-iso-command arguments)
  ((invoke "build-iso")
   (category 'deployment)
   (synopsis "构建 Guix System Live ISO")
   (help "[VARIANT] ...
构建 Live ISO 镜像，产物落到 dist/jeans-<variant>-<YYYYMMDD>.<arch>.iso。
不带参数则构建 %images 列出的所有变体；带参数只构建匹配 VARIANT 的。"))
  (%run (%apply-command "check-lock") #:real? #t)
  (every
   (cut eq? #t <>)
   (map
    (lambda (variant)
      (let* ([iso-name (%live-iso-filename variant)]
             [iso-path (string-append %repo-root "/dist/" iso-name)]
             [scm (string-append %repo-root "/iso/live-iso-" variant ".scm")])
        (unless (file-exists? scm) (error "找不到 ISO 配置" scm))
        (format #t "\tBUILD ISO\t~a~%" iso-name)
        (%guix `("repl" "--"
                 ,(string-append %tools-dir "/build-image.scm")
                 ,iso-path ,scm "--image-type=iso9660"))))
    (images-from-arguments arguments))))


;; --- Guix 频道 ---

(define-command (pull-command arguments)
  ((invoke "pull")
   (category 'guix)
   (synopsis "通过锁定频道执行 guix pull")
   (help "以 channel.lock 为频道清单执行 guix pull，把用户 profile
（~/.config/guix/current）对齐到仓库锁定的频道 commit。
显式传 --channels 而不依赖 /etc/guix/channels.scm：后者由系统 reconfigure
从 lock 生成，blue update 刷新 lock 后到下次 rebuild 之前一直是旧 pin。"))
  ;; 见 help：绕开部署时序，直接对齐仓库锁。
  (%guix `("pull" ,(string-append "--channels=" %channel-lock)
           "--allow-downgrades" "--fallback")))

;; --- 单频道刷新 ---

;; 单频道临时文件
;; 目标频道用 channel.scm 定义（commit 非 #f 时 pin），其余取 channel.lock 锁定版本
(define (%partial-channels-file target commit)
  (let ([out (string-append %tmp-dir "/update-channels.scm")])
    (if (dry-build?)
        (begin
          (format #t "[预演] 生成单频道刷新文件 ~a（目标: ~a~a，其余 pin）~%"
                  out target (if commit (format #f " pin@~a" commit) ""))
          ;; 预演时不实际生成临时文件，直接复用原 channel.scm 以通过后续的 dry-run 分支
          %channel-scm)
        (begin
          (mkdir-p %tmp-dir)
          ;; blue 的 Guile 缺 (guix openpgp) 等模块，宏展开会 unbound variable，故走 guix repl 子进程
          (%run `("guix" "repl"
                  ,(string-append %tools-dir "/gen-partial.scm")
                  ,target ,out
                  ,@(if commit (list commit) '()))
                #:real? #t)
          out))))

;; 解析更新参数
;; 参数 → (guix sub)：各侧 #f 不更新、'all 全量，guix 侧可为 (频道名 . commit)
(define (%update-scope arguments)
  (let loop ([rest arguments] [guix #f] [sub #f])
    ;; commit 为 #f 刷新到 branch 最新，字符串则 pin；sub 侧无单目标语法
    (match rest
      [() (list guix sub)]
      [("--guix" . more)
       (if guix (error "重复指定 --guix") (loop more 'all sub))]
      [((or "--sub" "--submodules") . more)
       (if sub
           (error "重复指定 --sub/--submodules")
           (loop more guix 'all))]
      [((or "-c" "--channel") name . more)
       (match guix
         [(n . _) (error "重复指定 -c/--channel")]
         ['all
          (if (string-null? name)
              (error "-c/--channel 不能为空")
              (loop more (cons name #f) sub))]
         [_ (error "-c/--channel 需搭配 --guix（用法: blue update --guix -c NAME [-C COMMIT]）")])]
      [((or "-C" "--commit") commit . more)
       (match guix
         [(name . #f)
          (if (string-null? commit)
              (error "-C/--commit 不能为空")
              (loop more (cons name commit) sub))]
         [(name . _) (error "重复指定 -C/--commit")]
         [_ (error "-C/--commit 需搭配 -c/--channel（用法: blue update --guix -c NAME -C COMMIT）")])]
      [_ (error "usage: blue update [--guix [-c NAME [-C COMMIT]]] [--sub]")])))

;; 提交锁文件
;; 锁文件有变化才提交（空提交会令 %run 报错）；签名失败降级无签名提交并告警
(define (%commit-lock file message)
  ;; dry-run 下锁不会被写，视作有变化以保留预演输出；git status 只读，真跑无害
  (when (or (dry-build?)
            (pair? (%pipe->lines (%shell-command
                                  `("git" "status" "--porcelain" "--" ,file)))))
    ;; 用 %run/soft 探测签名：%run 失败走 primitive-exit，catch #t 拦不住，降级会变死代码
    (if (nonzero? (%run/soft `("git" "commit" "-S" "-m" ,message ,file)))
        ;; 无人值守会话无 TTY，签名会卡死整个 update；lock bump 低风险，故降级
        (begin
          (format (current-error-port)
                  "[warn] 签名提交失败（pinentry 不可用？），降级无签名提交~%")
          (%run `("git" "commit" "-m" ,message ,file)))
        #t)))

(define (%lock-commit-message target)
  (match target
    ['all "build(channel.lock): bump channels"]
    [(name . #f) (format #f "build(channel.lock): bump ~a" name)]
    [(name . commit)
     (format #f "build(channel.lock): pin ~a at ~a"
             name (substring commit 0 (min 8 (string-length commit))))]))

;; 更新 guix 侧
;; 刷新与原子写委派 apply.scm update，此处只挑 channels 输入并在成功后提交锁
(define (%update-guix target)
  (let ([channels-file (if (eq? target 'all)
                            %channel-scm
                            (%partial-channels-file (car target) (cdr target)))])
    (%run (%apply-command "update" channels-file) #:real? #t)
    (%commit-lock %channel-lock (%lock-commit-message target))))

(define-command (update-command arguments)
  ((invoke "update")
   (category 'guix)
   (synopsis "更新 channel.lock 与子模块并提交")
   (help "[--guix [-c NAME [-C COMMIT]]] [--sub]
不带参数：guix 频道与子模块全部刷新。
--guix：只刷新 guix 频道；-c/--channel NAME 只刷新该频道，其余保持 channel.lock 锁定的 commit。
-C/--commit COMMIT：搭配 -c 使用，目标频道 pin 到指定 commit 而非刷新到最新。
--sub：只更新子模块（同 blue sub-update）。
guix 侧刷新失败（频道仓库拉取出错）自动重试 3 次，间隔 30 秒。"))
  (let ([scope (match (%update-scope arguments)
                 [(#f #f) '(all all)]
                 [scope scope])])
    (match scope
      [(guix sub)
       ;; 子模块属配置输入，先于锁刷新：bump 提交落在 lock 提交之下。
       (when sub
         (format #t "~%--- 子模块更新 ---~%")
         (%submodules-update))
       (when guix (%update-guix guix))
       ;; lock 刷新后自动对齐用户 profile；已对齐则 pull 直接跳过构建，仅 guix 侧更新时需要
       (when guix
         (format #t "~%--- 自动执行 blue pull（对齐用户 profile 到新 lock）---~%")
         (%call-command pull-command '()))])))

;; --- 子模块辅助 ---

;; 枚举子模块
;; 从 .gitmodules 得 (path . url)，按 path 排序；path 与 url 分查再按名拼对
(define (%gitmodules-key-values key)
  ;; 返回 ((name . value) ...)，name 取 submodule.<name>.<key> 中段；名字可含 '.' 且 ≠ path，故分查
  (filter-map
   (lambda (line)
     (and=> (string-match
             (string-append "^submodule\\.(.*)\\." key " (.*)$") line)
            (lambda (m)
              (cons (string-trim-both (match:substring m 1))
                    (string-trim-both (match:substring m 2))))))
   (%pipe->lines
    (%shell-command `("git" "config" "--file" ".gitmodules" "--get-regexp"
                      ,(string-append "^submodule\\..*\\" key "$"))))))

(define (%submodule-list)
  (let* ([paths (%gitmodules-key-values "path")]
         [urls (%gitmodules-key-values "url")])
    (sort
     (filter-map
      ;; p = (name . path)
      (lambda (p)
        (and=> (assoc-ref urls (car p))
               (lambda (url) (cons (cdr p) url))))
      paths)
     (lambda (a b) (string<? (car a) (car b))))))

;; 子模块是否脏
;; 工作区有未提交改动（含 staged）；git status 只读
(define (%submodule-dirty? path)
  (pair? (%pipe->lines
          (%shell-command `("git" "-C" ,path "status" "--porcelain")))))

;; 是否自有仓库
;; URL 指向自己的命名空间（ShineBreaker）；sub-push 只推自己的
(define (%own-repository? url)
  (string-contains url "/ShineBreaker/"))

;; 更新单个子模块
;; fetch + ff-only；返回 #t 表示 gitlink 有变化，脏、非快进或网络失败只告警并返回 #f
(define (%submodule-update-one path url)
  (format #t "--- ~a (~a)~%" path url)
  (cond
   [(not (file-exists? (string-append path "/.git")))
    (format (current-error-port) "[跳过] ~a 未 init，保留现状~%" path)
    #f]
   [(%submodule-dirty? path)
    (format (current-error-port) "[跳过] ~a 有未提交改动，保留现场~%" path)
    #f]
   [(nonzero? (%run/soft `("git" "-C" ,path "fetch" "--quiet" "origin")))
    (format (current-error-port) "[跳过] ~a fetch 失败（网络？），保留旧版本~%" path)
    #f]
   [else
    (let ([old (string-trim-both
                (string-join
                 (%pipe->lines
                   (%shell-command `("git" "-C" ,path "rev-parse" "HEAD"))) ""))])
       ;; detached HEAD 直接 checkout 远端分支，在分支上则 ff-only，本地领先或分叉即跳过
      (let ([rc (%run/soft
                 (if (string=? (string-trim-both
                                (string-join
                                 (%pipe->lines
                                  (%shell-command
                                   `("git" "-C" ,path "rev-parse" "--abbrev-ref" "HEAD"))) ""))
                               "HEAD")
                     `("git" "-C" ,path "checkout" "--quiet" "origin/main")
                     `("git" "-C" ,path "merge" "--ff-only" "origin/main")))])
        (if (nonzero? rc)
            (begin
              (format (current-error-port) "[跳过] ~a 非快进或冲突，保留旧版本~%" path)
              #f)
            (not (string=? old
                           (string-trim-both
                            (string-join
                             (%pipe->lines
                              (%shell-command `("git" "-C" ,path "rev-parse" "HEAD"))) "")))))))]))

;; 提交子模块 bump
;; 变化非空时以 %commit-paths 提交，只提交子模块路径，不吞用户已暂存内容
(define (%submodules-update)
  (let ([changed
         (filter-map (lambda (entry)
                       (and (%submodule-update-one (car entry) (cdr entry))
                            (car entry)))
                     (%submodule-list))])
    (if (null? changed)
        (format #t "子模块均为最新，无 bump 提交~%")
        (begin
          (%run `("git" "add" ,@changed))
          (%commit-paths "chore(submodules): bump 子模块" changed)))))

;; 推送自有子模块
;; 只推 URL 含 /ShineBreaker/ 的仓库；脏的跳过，避免推上半成品
(define (%submodules-push)
  (for-each
   (lambda (entry)
     (let ([path (car entry)] [url (cdr entry)])
       (cond
        [(not (%own-repository? url))
         (format #t "--- ~a: 非自有仓库，跳过推送~%" path)]
        [(not (file-exists? (string-append path "/.git")))
         (format (current-error-port) "[跳过] ~a 未 init~%" path)]
        [(%submodule-dirty? path)
         (format (current-error-port) "[跳过] ~a 有未提交改动，先提交再推~%" path)]
        [else
         (format #t "--- ~a~%" path)
         (let ([rc (%run/soft `("git" "-C" ,path "push" "origin" "HEAD:main"))])
           (when (nonzero? rc)
             (format (current-error-port) "[失败] ~a push 退出码 ~a，继续其余~%" path rc)))])))
   (%submodule-list)))

;; --- 子模块 ---

;; 更新子模块命令
;; blue update 默认调用，也可单跑；走 %run/soft 与只读管道，失败只告警不阻塞
(define-command (sub-update-command arguments)
  ((invoke "sub-update")
   (category 'submodule)
   (synopsis "更新全部子模块到各自远端最新（ff-only）")
   (help "逐个子模块 fetch origin 并快进到远端最新；含别人的仓库（如 rime-ice）。
gitlink 有变化时自动在父仓库提交一条 bump（chore(submodules): bump 子模块）。
安全边界：未 init、有未提交改动、非快进（本地分叉或领先）的子模块一律跳过并
在 stderr 告警，绝不覆盖现场。blue update 默认执行本命令（--sub 可单独指定）。"))
  (%submodules-update))

;; 推送子模块命令
;; 由人触发，blue sub-push 不会自动跑；只推自己的仓库
(define-command (sub-push-command arguments)
  ((invoke "sub-push")
   (category 'submodule)
   (synopsis "推送自有子模块到各自远端")
   (help "对 URL 含 /ShineBreaker/ 的子模块执行 git push origin HEAD:main。
别人的仓库（如 rime-ice）与未 init / 有未提交改动的子模块自动跳过。
注意：只推子模块自身，不动父仓库（父仓库推送仍由人工决定）。"))
  (%submodules-push))

;; 提交指定路径
;; 只提交指定路径，不吞用户已暂存的其他内容；dry-run 同 %commit-lock 打印预演
(define (%commit-paths message paths)
  (when (or (dry-build?)
            (pair? (%pipe->lines
                    (%shell-command `("git" "status" "--porcelain" "--" ,@paths)))))
    ;; 用 %run/soft 探测签名：%run 失败走 primitive-exit，catch 拦不住
    (if (nonzero? (%run/soft `("git" "commit" "-S" "-m" ,message "--" ,@paths)))
        (begin
          (format (current-error-port)
                  "[warn] 签名提交失败（pinentry 不可用？），降级无签名提交~%")
          (%run `("git" "commit" "-m" ,message "--" ,@paths)))
        #t)))

;; 取 git 单行结果
;; 只读管道；args 是程序名之后的实参，-C 须放在子命令前
(define (%git-rev args)
  (string-trim-both
   (string-join (%pipe->lines (%shell-command `("git" ,@args))) "")))

;; 推送并 bump
;; 先推自有子模块，再提交 gitlink bump，最后推父仓库；推送失败的子模块保留旧 gitlink
(define (%submodules-push-and-bump)
  (let ([failed '()] [bumped '()])
    (for-each
     (lambda (entry)
       (let ([path (car entry)] [url (cdr entry)])
         (cond
          [(not (%own-repository? url))
           (format #t "--- ~a: 非自有仓库，跳过~%" path)]
          [(not (file-exists? (string-append path "/.git")))
           (format (current-error-port) "[跳过] ~a 未 init~%" path)]
          [(%submodule-dirty? path)
           (format (current-error-port) "[跳过] ~a 有未提交改动，先提交再推~%" path)]
          [else
           (format #t "--- ~a~%" path)
           (if (nonzero? (%run/soft `("git" "-C" ,path "push" "origin" "HEAD:main")))
               (begin
                 (format (current-error-port)
                         "[失败] ~a 推送失败，保留旧 gitlink~%" path)
                 (set! failed (cons path failed)))
               (let ([head (%git-rev (list "-C" path "rev-parse" "HEAD"))]
                     [link (%git-rev (list "rev-parse" (string-append ":" path)))])
                 (unless (string=? head link)
                   (set! bumped (cons path bumped)))))])))
     (%submodule-list))
    ;; 主仓库未提交改动一律不碰，只推已有 commit
    (unless (null? bumped)
      (format #t "--- 主仓库 bump: ~a~%" (string-join (reverse bumped) ", "))
      (%commit-paths "chore(submodules): bump 子模块" (reverse bumped)))
    (format #t "--- 主仓库~%")
    (when (nonzero? (%run/soft '("git" "push" "origin" "HEAD:main")))
      (format (current-error-port) "[失败] 主仓库推送失败~%")
      (set! failed (cons "主仓库" failed)))
    (if (null? failed)
        (format #t "推送完成~%")
        (%subprocess-fail!
         1 (format #f "[汇总] ~a 项失败: ~a"
                   (length failed) (string-join (reverse failed) ", "))))))

;; 推送命令
;; 主仓库未提交改动不参与也不阻止；有未提交改动的子模块跳过
(define-command (push-command arguments)
  ((invoke "push")
   (category 'submodule)
   (synopsis "推送子模块、bump 指针并推送父仓库")
   (help "依次推送自有子模块 → 对本地 HEAD 与父仓库 gitlink 不一致者提交一条
bump（只提交这些路径，不吞其它暂存内容）→ 推送父仓库。

主仓库未提交改动一律不提交、也不阻止推送；子模块有未提交改动时跳过并告警；
推送失败的子模块保留旧 gitlink，最后以非零退出码汇总失败项。"))
  (%submodules-push-and-bump))

;; --- 维护 ---

;; 清理世代
;; system 删世代需 sudo；仅作为 gc 的内部过程
(define (%clean-generations)
  (%run '("sh" "-c" "sudo guix system delete-generations > /dev/null"))
  (%run '("sh" "-c" "guix home delete-generations > /dev/null")))

;; 清理产物命令
;; 独立维护命令；目录删除不走 %run，故显式检查 dry-build?
(define-command (clean-artifacts-command arguments)
  ((invoke "clean-artifacts")
   (category 'maintenance)
   (synopsis "移除仓库编译产物")
   (help "移除仓库内的 __pycache__、*.elc、*.o、*.a、*.so 文件以及 Emacs 运行时缓存目录。"))
  (for-each
   (match-lambda
     [(target type)
      (if (eq? type 'directory)
          (when (file-exists? target)
            (if (dry-build?)
                (format #t "\t[预演]\t移除 ~a~%" target)
                (begin
                  (format #t "移除 ~a~%" target)
                  (delete-file-recursively target))))
          (%run `("find" ,%repo-root "-type" "f" "-name" ,target
                  "-not" "-path" "*/.git/*"
                  "-print" "-delete")))])
   `(("__pycache__" directory)
     ("*.elc" file)
     ("*.o" file)
     ("*.a" file)
     ("*.so" file)
     ("main.el" file)
     ("org-roam.db" file))))

;; 回收命令
;; 删旧世代 → guix gc → 删旧 EFI，均需人工触发
(define-command (gc-command arguments)
  ((invoke "gc")
   (category 'maintenance)
   (synopsis "删除旧世代、执行 Guix GC 并清理旧 Guix EFI 文件")
   (help "依次删除旧 system/home 世代、执行 guix gc 并删除 /efi/EFI/Guix/OLD-*.EFI。删除 system 世代与 EFI 文件需要 sudo。"))
  (%clean-generations)
  (%run '("guix" "gc"))
  ;; %run 无 shell 展开，OLD-*.EFI 须在 Guile 侧收集后逐个删除；ESP 挂载点是 /efi
  (let ([stale (or (false-if-exception
                    (scandir "/efi/EFI/Guix" (cut string-prefix? "OLD-" <>)))
                   '())])
    (if (null? stale)
        (format #t "没有待清理的 OLD-*.EFI~%")
        (for-each (lambda (name)
                    (%run `("sudo" "rm" "-rf" ,(string-append "/efi/EFI/Guix/" name))))
                  stale))))

(define-command (reuse-command arguments)
  ((invoke "reuse")
   (category 'maintenance)
   (synopsis "为文件补充 SPDX 版权和许可证头"))
  (%run `("reuse" "annotate"
          "--copyright" "BrokenShine <xchai404@gmail.com>"
          "--license" "MIT"
          "--skip-unrecognised" "--recursive"
          "--year" ,(strftime "%Y" (localtime (time-second (current-time))))
          ".")))

;; 格式化命令
;; 委派 tools/doc-format.sh：先 doc-punct.py 规范标点，再 prettier 统一 Markdown
(define-command (format-command arguments)
  ((invoke "format")
   (category 'maintenance)
   (synopsis "规范化仓库文档的中文标点与 Markdown 排版")
   (help "按仓库文档规范跑两级格式化：

1. doc-punct.py 规范中文标点与中英间距（规则见 docs/scripts/repo/doc-punct.md）；
2. prettier 统一 Markdown 结构——表格列宽、列表缩进、末尾换行。

正文不做折行：仓库规范禁止把段落按固定列宽切断，.prettierrc.json 的
proseWrap=preserve 即为此设；文档内嵌的代码块也不重排，示例的写法归作者。

不带 FILE 时经 doc-punct.py --list 取仓库自有文档清单（排除 vendored
子模块与 agent skills）。.org 只跑标点一级，prettier 不认 org。

  blue format                处理全部文档
  blue format README.org  只处理指定文件
  blue --dry-run format      仅预演打印，不执行脚本
  blue format --check        只报告待处理项，有改动退出 1"))
  (%run `("bash" ,(string-append %tools-dir "/doc-format.sh") ,@arguments)))

;; 目录树命令
;; 深度优先级：标记内 depth=N > ORG_STRUCTOR_DEPTH > 默认 4；ORG_STRUCTOR_DRY=1 预览
(define-command (structor-command arguments)
  ((invoke "structor")
   (category 'maintenance)
   (synopsis "刷新 AGENTS.md 中自动生成的目录树章节")
   (help "[TARGET] ...
刷新所有 structor 目标，或仅刷新指定的 AGENTS.md。
可见性遵循 .gitignore（git ls-files 驱动）。
深度优先级：标记内 `<!-- structor:begin depth=N -->` > ORG_STRUCTOR_DEPTH > 默认 4。"))
  (let* ([depth (or (and=> (getenv "ORG_STRUCTOR_DEPTH") string->number) 4)]
         [targets (if (null? arguments) (%structor-targets) arguments)]
         [dry? (or (and=> (getenv "ORG_STRUCTOR_DRY") (negate string-null?))
                   (dry-build?))])
    (run-structor targets #:depth depth #:dry? dry?)))

;; --- 签名补齐 ---

;; 本人邮箱
;; 补签只处理作者为此邮箱的提交
(define %signature-email "brokenshine@noreply.codeberg.org")

;; 待补签提交
;; origin/main..HEAD 中未签名且作者是自己的 (hash message)，新到旧；git log 只读
(define (%unsigned-commits range)
  (filter-map
   (lambda (line)
     ;; 邮箱过滤防误伤：cherry-pick 的上游提交作者不同，amend 等于篡改他人签名
     (and=> (string-match "^([0-9a-f]+) (N) \\[([^]]*)\\] (.*)$" line)
            (lambda (m)
              (and (string=? (match:substring m 3) %signature-email)
                   (list (match:substring m 1) (match:substring m 4))))))
   (%pipe->lines
    (%shell-command
     `("git" "log" "--pretty=format:%H %G? [%ae] %s" ,range)))))

;; 异常签名提交
;; range 内 E/B 等过期或坏签名提交，只报告不重签（重签会连别人的提交一起改写）
(define (%abnormal-signatures range)
  (filter (cut string-match "^[0-9a-f]+ [EB]" <>)
          (%pipe->lines
           (%shell-command
            `("git" "log" "--pretty=format:%H %G? [%ae] %s" ,range)))))

;; 补签提交
;; rebase --exec 逐个 amend -S，只许在未推送区间执行；显式传 BASE 的风险由调用者自担
(define (%resign-commits range)
  (let* ([unsigned (%unsigned-commits range)]
         [abnormal (%abnormal-signatures range)])
    (cond
     [(null? unsigned)
      (format #t "未推送区间内没有待补签的提交")
      (unless (null? abnormal)
        (format #t "（另有 ~a 条 E/B 状态签名，仅报告不重签）" (length abnormal)))
      (format #t "~%")]
     [else
      (format #t "待补签 ~a 个提交（新→旧）：~%" (length unsigned))
      (for-each (match-lambda
                  [(hash message) (format #t "  ~a ~a~%" (substring hash 0 8) message)])
                unsigned)
      (for-each (lambda (line)
                  (format (current-error-port) "  [E/B] ~a~%" line))
                abnormal)
      ;; range 形如 origin/main..HEAD，rebase 需要排除端 base；--exec 对 base 之后的提交逐个 amend -S
      (let ([base (car (string-split range #\.))])
        (format #t "rebase 补签中（失败时可用 git rebase --abort 回退）…~%")
        ;; 签名中途失败时 rebase 停在半途；%run 非零退出即中止 blue 并保留现场
        (%run `("git" "rebase" "--exec"
                "git commit --amend --no-edit -S"
                "--onto" ,base ,base "HEAD"))
        (format #t "[OK] 补签完成~%"))])))

;; 补签命令
;; 为未推送且未签名（作者为本人）的提交补 GPG 签名；rebase 重写历史，须线性，E/B 只报告
(define-command (resign-command arguments)
  ((invoke "resign")
   (category 'maintenance)
   (synopsis "给未推送的未签名提交批量补签")
   (help "[BASE]
找出 origin/main..HEAD 内未签名（%G?=N）且作者邮箱为自己的提交，
git rebase --exec 'git commit --amend --no-edit -S' 逐个补签。
不带参数以 origin/main 为基点（安全：只动未推送历史）；
显式传 BASE 则重写 BASE 之后的全部历史，含已推送提交，后果自负。
签名失败时中止并提示 git rebase --abort 回退。"))
  (%resign-commits
   (if (null? arguments) "origin/main..HEAD" (string-append (car arguments) "..HEAD"))))

;; 扫描命令
;; 额外裸参数作为正则扩展；GUIX_SECRET_SCAN_FAIL_ON_FIND=0 把报错降为警告
(define-command (secret-scan-command arguments)
  ((invoke "secret-scan")
   (category 'validation)
   (synopsis "扫描文本配置文件中疑似泄漏的密钥")
   (help "[DIR] [PATTERN] ...
扫描 DIR（默认为 dotfiles/immutable）。额外正则模式可作为后续参数传入。
设置 GUIX_SECRET_SCAN_FAIL_ON_FIND=0 可仅警告而不报错。"))
  (let* ([dir (if (null? arguments) "dotfiles/immutable" (first arguments))]
         [extra (if (null? arguments) '() (cdr arguments))]
         [fail? (not (string=? (or (getenv "GUIX_SECRET_SCAN_FAIL_ON_FIND") "1") "0"))])
    (scan-secrets dir fail? extra)))

;; --- Stow ---

;; stow 命令
;; 用法细节见命令 help 文本
(define-command (stow-command arguments)
  ((invoke "stow")
   (category 'stow)
   (synopsis "用 GNU Stow 管理频繁变动的 dotfiles")
   (help "[--adopt|--restow|--delete] PKG ...
GNU Stow 直链部署 dotfiles/mutable/PKG/ 到 $HOME。改源即生效（无需 blue home）。

模式:
  blue stow PKG ...          从源部署（创建软链接）
  blue stow --adopt PKG ...  把 $HOME 下已有文件移动到源目录，再建软链接
  blue stow --restow PKG ... 强制重建所有软链接（先删除再重建）
  blue stow --delete PKG ... 删除软链接（$HOME 下变回实际文件）

PKG 支持一层分组路径（如 agents/dsh，对应 dotfiles/mutable/agents/dsh/）。

包识别（stow-all 枚举依据）:
  dotfiles/mutable/<PKG>/.stow-package      存在即该目录是一个包（空文件，仅作身份声明）
  无标记目录视为分组，下钻一层收集带标记子目录；blue stow 显式包名只查目录存在
--no-folding（默认）/ folding: 目标目录默认保持为真实目录、stow 只对单个文件建软链，
保护应用运行时产物（logs/、state.db、sessions/ 等）不污染源。想让某个包改用整目录
折叠（目标目录本身变成指向源的软链），在该包目录下放 .stow-folding 标记文件即可。
批量操作所有包见 `blue stow-all`。

folding 控制:
  dotfiles/mutable/<PKG>/.stow-folding      存在即对该包启用 tree folding（opt-in）
  其余包默认 --no-folding
忽略机制（每包 + 命令行）:
  dotfiles/mutable/<PKG>/.stow-local-ignore  每包 Perl 正则，逐行，# 注释允许
  --ignore=REGEX              命令行一次性（blueprint 内部固定加 --ignore=\\.stow-(folding|package)$）

源目录布局: dotfiles/mutable/PKG/.local/share/dsh/ -> ~/.local/share/dsh/
改后用 git commit 备份。配合 dotfiles/immutable/ 的 Guix stow（仅读源）使用。"))
  (let* ([parsed (parse-stow-args arguments)]
         [mode (assq-ref parsed 'mode)]
         [packages (assq-ref parsed 'packages)]
         [home (or (getenv "HOME") "/root")])
    (when (null? packages)
      (error "stow: 至少需要一个包名（批量操作请用 blue stow-all）"))
    (unless (file-exists? %stow-dir)
      (error (format #f "stow 源目录不存在: ~a" %stow-dir)))
    (for-each (cut %stow-package <> mode home) packages)))

;; 批量 stow
;; 裸参数作包名过滤（为空取全部）；逐一执行，遇错即停
(define-command (stow-all-command arguments)
  ((invoke "stow-all")
   (category 'stow)
   (synopsis "对 dotfiles/mutable/ 下所有包批量执行 stow 操作")
   (help "[--adopt|--restow|--delete]
枚举 dotfiles/mutable/ 下所有包（含一层分组目录内的包，如 agents/dsh），逐个执行。默认为部署。

  blue stow-all              部署所有包
  blue stow-all --restow     重建所有软链接（最常用）
  blue stow-all --delete     撤销所有软链接（$HOME 下变回实际文件）
  blue stow-all --adopt      把 $HOME 下已有文件收养进各包源

逐一执行，遇错即停（与 blue stow 一致）。语义同 blue stow，见其帮助。"))
  (let* ([parsed (parse-stow-args arguments)]
         [mode (assq-ref parsed 'mode)]
         ;; --restow 等模式开关之外的裸参数视为包名过滤；为空则取全部。
         [only (assq-ref parsed 'packages)]
         [home (or (getenv "HOME") "/root")])
    (unless (file-exists? %stow-dir)
      (error (format #f "stow 源目录不存在: ~a" %stow-dir)))
    (let ([packages
           (if (null? only)
               (%stow-list-packages)
               (filter (cut member <> only) (%stow-list-packages)))])
      (when (null? packages)
        (error "stow-all: dotfiles/mutable/ 下无可用包（或指定的包不存在）"))
      (format #t "stow-all: 共 ~a 个包，模式=~a~%" (length packages) mode)
      (for-each (cut %stow-package <> mode home) packages))))

;; --- 帮助 ---

(define-command (list-command arguments)
  ((invoke "list")
   (category 'help)
   (synopsis "列出项目指令")
   (help "列出本项目可用指令及其用途。"))
  (print-command-list))

;; 命令分类表
;; 单一清单，驱动 blue list 展示与注册；须定义在全部命令之后，quasi-quote 定义时取值
(define %command-categories
  `(("部署 (deployment)" ,rebuild-command ,prebuild-command ,home-command
     ,init-command ,build-iso-command)
    ("Guix 频道 (guix)" ,pull-command ,update-command)
    ("子模块 (submodule)" ,sub-update-command ,sub-push-command ,push-command)
    ("维护 (maintenance)" ,clean-artifacts-command
     ,format-command ,gc-command ,resign-command ,reuse-command ,structor-command)
    ("Stow (stow)" ,stow-command ,stow-all-command)
    ("验证 (validation)" ,secret-scan-command)
    ("帮助 (help)" ,list-command)))

(define (print-command-list)
  (display "本项目自写指令：\n")
  (for-each
   (lambda (cat)
     (format #t "~%  ~a~%" (car cat))
     (for-each
      (lambda (cmd)
        (format #t "    ~a\t~a~%" (command-invoke cmd) (command-synopsis cmd)))
      (cdr cat)))
   %command-categories)
  (format #t "~%共 ~a 条。详细帮助：blue help <命令名>~%"
          (length (concatenate (map cdr %command-categories)))))

;; --- 入口点 ---

(blueprint
 (commands (concatenate (map cdr %command-categories))))
