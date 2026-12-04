(use-modules (ice-9 ftw)
             (ice-9 popen)
             (ice-9 rdelim)
             (ice-9 textual-ports)
             (srfi srfi-13))

(define (die message)
  (format (current-error-port) "logind-lock-bridge: ~a~%" message)
  (exit 1))

(define search-path-list
  (string-split (or (getenv "PATH") "") #\:))

(define gdbus
  (or (search-path search-path-list "gdbus")
      (die "找不到 gdbus 命令")))

(define nosdshell
  (or (search-path search-path-list "nosdshell")
      (die "找不到 nosdshell 命令")))

(define (lock-screen)
  (system* nosdshell "ipc" "call" "lockScreen" "lock"))

(let ([port (open-pipe* OPEN_READ gdbus "monitor" "--system"
                        "--dest" "org.freedesktop.login1")])
  (let loop ()
    (let ([line (read-line port)])
      (unless (eof-object? line)
        (when (or (string-contains line
                                   "org.freedesktop.login1.Session.Lock ()")
                  (string-contains line
                                   "org.freedesktop.login1.Manager.PrepareForSleep (true"))
          (lock-screen))
        (loop))))
  (let ([status (close-pipe port)])
    (unless (zero? status)
      (exit 1))))
