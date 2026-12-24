(use-modules (ice-9 popen)
             (ice-9 rdelim)
             (ice-9 threads)
             (ice-9 format)
             (rnrs bytevectors)
             (rnrs io ports)
             (srfi srfi-13))

(define (pick-x11 types)
  (cond [(string-contains types "x-special/gnome-copied-files")
         (list "x-special/gnome-copied-files" "text/uri-list" 'uri)]
        [(or (string-contains types "application/x-qt-image")
             (string-contains types "text/uri-list"))
         (list "text/uri-list" "text/uri-list" 'uri)]
        [(string-contains types "image/png") (list "image/png" "image/png" 'raw)]
        [(string-contains types "image/jpeg") (list "image/jpeg" "image/jpeg" 'raw)]
        [(string-contains types "text/plain;charset=utf-8")
         (list "text/plain;charset=utf-8" "text/plain" 'text)]
        [(string-contains types "UTF8_STRING") (list "UTF8_STRING" "text/plain" 'text)]
        [(string-contains types "text/plain") (list "text/plain" "text/plain" 'text)]
        [(string-contains types "text/html") (list "text/html" "text/html" 'raw)]
        [else #f]))

(define (pick-wayland types)
  (cond [(or (string-contains types "application/x-qt-image")
             (string-contains types "text/uri-list"))
         (list "text/uri-list" 'uri)]
        [(string-contains types "image/png") (list "image/png" 'raw)]
        [(string-contains types "image/jpeg") (list "image/jpeg" 'raw)]
        [(string-contains types "text/plain;charset=utf-8")
         (list "text/plain;charset=utf-8" 'text)]
        [(string-contains types "text/plain") (list "text/plain" 'text)]
        [(string-contains types "text/html") (list "text/html" 'raw)]
        [else #f]))

(define %lock (make-mutex))
(define %log-lock (make-mutex))
(define %last-dir "")
(define %last-time 0)
(define %last-norm #f)

(define (now-us)
  (let* ([t (gettimeofday)] [rest (cdr t)])
    (+ (* (car t) 1000000) (if (pair? rest) (car rest) rest))))

(define (logline tag fmt . args)
  (dynamic-wind
    (lambda () (lock-mutex %log-lock))
    (lambda ()
      (format #t "[~a ~a] ~?\n"
              (strftime "%H:%M:%S" (localtime (car (gettimeofday)))) tag fmt args)
      (force-output))
    (lambda () (unlock-mutex %log-lock))))

(define (clip-read . args)
  (let* ([p (apply open-pipe* OPEN_READ "timeout" "10" args)]
         [bv (get-bytevector-all p)]
         [status (close-pipe p)])
    (and (not (eof-object? bv)) (zero? status)
         (> (bytevector-length bv) 0) bv)))

(define (clip-write bv . args)
  (catch #t
    (lambda ()
      (let ([p (apply open-pipe* OPEN_WRITE "timeout" "10" args)])
        (put-bytevector p bv)
        (force-output p)
        (zero? (close-pipe p))))
    (lambda args #f)))

(define (norm-text bv)
  (string->utf8
   (string-filter (lambda (c) (not (memv c '(#\nul #\newline #\return #\space #\tab))))
                  (utf8->string bv))))

(define (norm-uri bv)
  (define (strip-file-uri s)
    (if (string-prefix? "file://" s) (substring s 7) s))
  (let loop ([lines (string-split (utf8->string bv) #\newline)]
             [acc '()])
    (cond [(null? lines)
           (string->utf8 (apply string-append (reverse acc)))]
          [else
           (let ([t (string-trim-both (car lines))])
             (cond [(or (member t '("copy" "cut")) (string=? t ""))
                    (loop (cdr lines) acc)]
                   [else (loop (cdr lines) (cons (strip-file-uri t) acc))]))])))

(define (normalize bv mode)
  (catch #t
    (lambda ()
      (let ([r (case mode
                 [(text) (norm-text bv)]
                 [(uri) (norm-uri bv)]
                 [else bv])])
        (and (> (bytevector-length r) 0) r)))
    (lambda args #f)))

(define (sanitize-uri-list bv)
  (let loop ([lines (string-split (utf8->string bv) #\newline)]
             [acc '()])
    (if (null? lines)
        (string->utf8 (string-join (reverse acc) "\n"))
        (let ([t (string-trim-both (car lines))])
          (cond [(or (member t '("copy" "cut")) (string=? t ""))
                 (loop (cdr lines) acc)]
                [(string-prefix? "/" t)
                 (loop (cdr lines) (cons (string-append "file://" t) acc))]
                [else (loop (cdr lines) (cons t acc))])))))

(define (wait-out-suppression! opposite-dir)
  (let loop ()
    (lock-mutex %lock)
    (let ([sup (and (string=? %last-dir opposite-dir)
                    (< (- (now-us) %last-time) 1000000))])
      (unlock-mutex %lock)
      (when sup (usleep 100000) (loop)))))

(define (same-as-last? norm)
  (lock-mutex %lock)
  (let ([r (and %last-norm norm (bytevector=? %last-norm norm))])
    (unlock-mutex %lock)
    r))

(define (record! dir norm)
  (lock-mutex %lock)
  (set! %last-dir dir)
  (set! %last-time (now-us))
  (set! %last-norm norm)
  (unlock-mutex %lock))

(define (handle-x11->wayland)
  (let* ([types-bv (clip-read "xclip" "-selection" "clipboard" "-t" "TARGETS" "-o")]
         [types (and types-bv (catch #t (lambda () (utf8->string types-bv))
                                (lambda args #f)))])
    (when types
      (let ([pick (pick-x11 types)])
        (when pick
          (let* ([src (car pick)] [dst (cadr pick)] [mode (caddr pick)])
            (let ([data (clip-read "xclip" "-selection" "clipboard" "-o" "-t" src)])
              (when data
                (let ([norm (normalize data mode)])
                  (when (and norm (not (same-as-last? norm)))
                    (logline "X2W" "同步 ~a (~a 字节)" dst (bytevector-length data))
                    (let ([out (if (eq? mode 'uri) (sanitize-uri-list data) data)])
                      (record! "X2W" norm)
                      (clip-write out "wl-copy" "-t" dst))))))))))))

(define (handle-wayland->x11)
  (let* ([types-bv (clip-read "wl-paste" "--list-types")]
         [types (and types-bv (catch #t (lambda () (utf8->string types-bv))
                                (lambda args #f)))])
    (when types
      (let ([pick (pick-wayland types)])
        (when pick
          (let* ([src (car pick)] [mode (cadr pick)])
            (let ([data (clip-read "wl-paste" "-n" "-t" src)])
              (when data
                (let ([norm (normalize data mode)])
                  (when (and norm (not (same-as-last? norm)))
                    (let* ([out (if (eq? mode 'uri) (sanitize-uri-list data) data)]
                           [target (if (or (string=? src "text/plain")
                                           (string=? src "text/plain;charset=utf-8"))
                                       "UTF8_STRING" src)])
                      (logline "W2X" "同步 ~a (~a 字节)" target (bytevector-length data))
                      (record! "W2X" norm)
                      (clip-write out "xclip" "-selection" "clipboard" "-i" "-t"
                                  target))))))))))))

(define (x11-watcher)
  (logline "SYS" "X11 监视线程启动")
  (let loop ([fast-exits 0])
    (let ([t0 (now-us)])
      (system* "timeout" "3600" "clipnotify")
      (let ([elapsed (- (now-us) t0)])
        (cond [(< elapsed 100000)
               (if (>= fast-exits 4)
                   (begin (logline "ERR" "clipnotify 持续秒退，X11 事件源失效，守护退出")
                          (primitive-exit 1))
                   (begin (sleep 1) (loop (1+ fast-exits))))]
              [else
               (usleep 30000)
               (wait-out-suppression! "W2X")
               (handle-x11->wayland)
               (loop 0)])))))

(define (wayland-watcher)
  (logline "SYS" "Wayland 监视启动")
  (let ([p (open-pipe* OPEN_READ "wl-paste" "--watch" "echo")])
    (let loop ()
      (let ([line (read-line p)])
        (if (eof-object? line)
            (begin (logline "ERR" "wl-paste --watch 退出，守护退出") (primitive-exit 1))
            (begin (usleep 30000)
                   (wait-out-suppression! "X2W")
                   (handle-wayland->x11)
                   (loop)))))))

(define (main)
  (unless (and (getenv "DISPLAY") (getenv "WAYLAND_DISPLAY"))
    (logline "ERR" "缺少 DISPLAY / WAYLAND_DISPLAY，退出")
    (primitive-exit 1))
  (logline "SYS" "clipsync 启动: DISPLAY=~a WAYLAND_DISPLAY=~a"
           (getenv "DISPLAY") (getenv "WAYLAND_DISPLAY"))
  (make-thread x11-watcher)
  (wayland-watcher))

(main)
