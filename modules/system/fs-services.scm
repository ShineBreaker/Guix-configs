;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; modules/system/fs-services.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (bluebox packages blue)

             (gnu)
             (gnu home)
             (gnu home services)
             (gnu home services desktop)
             (gnu home services dotfiles)
             (gnu home services fontutils)
             (gnu home services gnupg)
             (gnu home services niri)
             (gnu home services shells)
             (gnu home services shepherd)
             (gnu home services sound)
             (gnu home services syncthing)
             (gnu home services xdg)
             (gnu packages admin)
             (gnu packages bash)
             (gnu packages freedesktop)
             (gnu packages guile)
             (gnu packages image)
             (gnu packages package-management)
             (gnu packages version-control)
             ((gnu packages power) #:hide (tuned))
             (gnu packages rust-apps)
             ((gnu packages video) #:select (kvmfr-linux-module))
             (gnu services)
             (gnu services linux)
             ((gnu services desktop) #:select (kanata-service-type kanata-configuration))
             (gnu services networking)
             (gnu services shepherd)
             (gnu system accounts)
             (gnu system nss)
             (gnu system pam)

             (guix channels)
             (guix download)
             (guix gexp)
             (guix git-download)
             (guix modules)
             (guix packages)
             (guix utils)

             (ice-9 match)

             (jeans home services desktop)
             (jeans home services emacs-xyz)
             (jeans home services hardware)
             (jeans home services telemetry)
             (jeans home services tools)
             (jeans packages android)
             (jeans packages desktop)
             (jeans packages emacs-xyz)
             (jeans packages hardware)
             (jeans packages java)
             (jeans services android)
             (jeans services hardware)
             (jeans services nix-ld)
             (jeans services tools)

             (nosd home services desktop)

             (nongnu packages firmware)
             (nongnu packages linux)
             (nongnu system linux-initrd)

             (rosenthal bootloader limine)
             (rosenthal home services desktop)
             (rosenthal packages networking)
             (rosenthal packages wm)
             (rosenthal services base)
             (rosenthal services desktop)
             (rosenthal services games)
             (rosenthal services networking)
             (rosenthal services shellutils)
             (rosenthal utils file)
             (rosenthal utils packages)

             (srfi srfi-1))

(use-package-modules android
                     base
                     commencement
                     compression
                     cups
                     fcitx5
                     firmware
                     freedesktop
                     games
                     gl
                     glib
                     gnome
                     gnupg
                     gnustep
                     golang-crypto
                     gstreamer
                     hardware
                     java
                     kde-internet
                     linux
                     multiprecision
                     nss
                     package-management
                     polkit
                     rust-apps
                     shells
                     tls
                     video
                     webkit
                     window-management
                     xdisorg)

(use-service-modules authentication
                     containers
                     databases
                     dbus
                     desktop
                     dns
                     guix
                     linux
                     pam-mount
                     pm
                     shepherd
                     sound
                     ssh
                     sysctl
                     virtualization
                     xorg)

(use-modules ((nongnu packages game-client) #:select (steam)))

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
