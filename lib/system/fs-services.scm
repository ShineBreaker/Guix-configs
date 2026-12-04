;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/fs-services.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu services shepherd)
             (guix gexp)
             (guix modules)
             (gnu packages base))

(define %system-fs-services
  (list (simple-service 'cleanup-/tmp shepherd-root-service-type
                        (list (shepherd-service
                               (provision (list 'cleanup-/tmp))
                               (requirement '(file-systems))
                               (documentation "Empty /tmp once per boot.")
                               (one-shot? #t)
                               (auto-start? #t)
                               (respawn? #t)
                               (modules %default-modules)
                               (start (with-imported-modules (source-module-closure
                                                              '((guix build utils)))
                                                             #~(lambda ()
                                                                 (use-modules (guix build utils))
                                                                 (unless (file-exists? "/run/cleanup-tmp-done")
                                                                   (false-if-exception
                                                                    (invoke #$(file-append findutils "/bin/find")
                                                                            "/tmp" "-mindepth" "1" "-delete"))
                                                                   (chmod "/tmp" #o1777)
                                                                   (call-with-output-file "/run/cleanup-tmp-done"
                                                                     (lambda (port)
                                                                       (display "done" port))))
                                                                 #t)))
                               (stop #~(const #f)))))
     
           (simple-service 'cleanup-/tmp-prereq user-processes-service-type
                           (list 'cleanup-/tmp))))

(define %system-trash-utab-service
  (list (simple-service 'trash-utab shepherd-root-service-type
                        (list (shepherd-service
                               (provision (list 'trash-utab))
                               (requirement '(file-systems))
                               (documentation "Inject x-gvfs-trash into /run/mount/utab for user data mounts.")
                               (one-shot? #t)
                               (auto-start? #t)
                               (respawn? #t)
                               (modules (cons '(ice-9 rdelim) %default-modules))
                               (start (with-imported-modules (source-module-closure '((guix build utils)))
                                                             #~(lambda ()
                                                                 (let ([home-prefix (string-append "/home/" #$username)]
                                                                       [entries '()])
                                                                   (define (source-of fields)
                                                                     (let loop ([fs (cdr fields)] [idx 1])
                                                                       (cond [(null? fs) #f]
                                                                             [(string=? (car fs) "-")
                                                                              (and (>= (length fields) (+ idx 3))
                                                                                   (list-ref fields (+ idx 2)))]
                                                                             [else (loop (cdr fs) (1+ idx))])))
                                                                   (call-with-input-file "/proc/self/mountinfo"
                                                                     (lambda (port)
                                                                       (let loop ()
                                                                         (let ([line (read-line port)])
                                                                           (unless (eof-object? line)
                                                                             (let ([fields (string-tokenize line)])
                                                                               (when (>= (length fields) 10)
                                                                                 (let ([id (list-ref fields 0)]
                                                                                       [root (list-ref fields 3)]
                                                                                       [target (list-ref fields 4)]
                                                                                       [source (source-of fields)])
                                                                                   (when (and source
                                                                                              (not (string=? root "/"))
                                                                                              (or (string=? target "/data")
                                                                                                  (string-prefix? home-prefix target)))
                                                                                     (set! entries
                                                                                           (cons (string-append
                                                                                                  "ID=" id " SRC=" source
                                                                                                  " TARGET=" target
                                                                                                  " ROOT=" root
                                                                                                  " OPTS=x-gvfs-trash")
                                                                                                 entries))))))
                                                                             (loop))))))
                                                                   (mkdir-p "/run/mount")
                                                                   (call-with-output-file "/run/mount/utab"
                                                                     (lambda (port)
                                                                       (for-each (lambda (entry)
                                                                                   (display entry port)
                                                                                   (newline port))
                                                                                 (reverse entries))))
                                                                   (chmod "/run/mount/utab" #o644)
                                                                   #t))))
                               (stop #~(const #f)))))))

(define %system-udisks-service
  (list (simple-service 'udisks-ntfs3 etc-service-type
                              (list `("udisks2/mount_options.conf"
                                      ,(local-file "../../tmp/mount_options.conf"))))))
