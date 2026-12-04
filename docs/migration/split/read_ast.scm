;; 读入配置文件，按 Guile 读取器语义展开 #~ / #$ 语法，
;; 每个顶层 form 以 write 规范化后写一行到 ast/<slug>.sexp。
;; 用法: guile --no-auto-compile reader.scm <repo-root> <outdir> <relpath>...
(use-modules (ice-9 textual-ports)
             (srfi srfi-1))

(read-hash-extend #\~
                  (lambda (chr port)
                    (list 'gexp (read port))))
(read-hash-extend #\$
                  (lambda (chr port)
                    (let ((c (peek-char port)))
                      (if (and c (eqv? c #\@))
                          (begin (read-char port)
                                 (list 'ungexp-splicing (read port)))
                          (list 'ungexp (read port))))))

;; 自定义打印：裸引用/准引用不走缩写，dotted pair 显式写点，
;; 这样 (k . ,v) 这类 alist 不会在往返中退化成三元素列表。
(define (pr x port)
  (cond
   ((pair? x)
    (display "(" port)
    (let loop ((y x) (first #t))
      (cond ((pair? y)
             (unless first (display " " port))
             (pr (car y) port)
             (loop (cdr y) #f))
            ((null? y) (display ")" port))
            (else (display " . " port) (pr y port) (display ")" port)))))
   ((vector? x)
    (display "#(" port)
    (let loop ((i 0))
      (when (< i (vector-length x))
        (unless (zero? i) (display " " port))
        (pr (vector-ref x i) port)
        (loop (+ i 1))))
    (display ")" port))
   (else (write x port))))

(define (slug path)
  (string-map (lambda (c) (if (or (char-alphabetic? c) (char-numeric? c) (char=? c #\.) (char=? c #\-)) c #\_))
              (string-append path)))

(define (main args)
  (let* ((root (cadr args))
         (outdir (caddr args))
         (files (cdddr args)))
    (for-each
     (lambda (rel)
       (let* ((path (string-append root "/" rel))
              (port (open-input-file path))
              (out (open-output-file (string-append outdir "/" (slug rel) ".sexp"))))
         (let loop ((n 0))
           (let ((datum (read port)))
             (cond ((eof-object? datum)
                    (close-input-port port)
                    (close-output-port out)
                    (format (current-error-port) "~a: ~a forms~%" rel n))
                   (else
                    (pr datum out)
                    (newline out)
                    (loop (+ n 1))))))))
     files)))
(main (command-line))
