(use-modules (srfi srfi-1))
(define (visible-pairs spec)
  (let ((iface (catch #t (lambda () (resolve-interface spec)) (lambda _ #f))))
    (and iface
         (let loop ((mods (list iface)) (seen '()) (acc '()))
           (if (null? mods) acc
               (let ((m (car mods)))
                 (if (memq m seen)
                     (loop (cdr mods) seen acc)
                     (let ((own '()))
                       (module-for-each (lambda (sym var) (set! own (cons (cons sym var) own))) m)
                       (loop (append (module-uses m) (cdr mods))
                             (cons m seen)
                             (append own acc))))))))))

(define per-module (map visible-pairs specs))
(define by-sym (make-hash-table))
(for-each
 (lambda (idx)
   (let ((seen '()))
     (for-each
      (lambda (p)
        (let ((sym (car p)) (var (cdr p)))
          (unless (memq sym seen)
            (set! seen (cons sym seen))
            (hashq-set! by-sym sym (cons (cons idx var) (hashq-ref by-sym sym '()))))))
      (list-ref per-module idx))))
 (iota (length specs)))

;; 绑定输出
;; 每条输出 idx|symbol|gid；gid 为同变量（eq?）在模块序首次出现的下标，重导出与 module-use! 绑定因此同 gid
(for-each
 (lambda (idx)
   (let ((seen '()))
     (for-each
      (lambda (p)
        (let ((sym (car p)) (var (cdr p)))
          (unless (memq sym seen)
            (set! seen (cons sym seen))
            (let* ((all (reverse (hashq-ref by-sym sym)))
                   (same (find (lambda (q) (eq? (cdr q) var)) all)))
              (format #t "~a|~a|~a\n" idx sym (car same))))))
      (list-ref per-module idx))))
 (iota (length specs)))
