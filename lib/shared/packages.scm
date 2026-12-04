;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/shared/packages.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (bluebox packages blue)
             (gnu packages guile)
             (guix gexp)
             (guix packages)
             (guix utils)
             ((nongnu packages game-client) #:select (steam)))

(define blue-fix
  (package
   (inherit blue)
   (inputs
    (modify-inputs (package-inputs blue)
                   (replace "guile" guile-3.0-latest)))
   (arguments
    (substitute-keyword-arguments (package-arguments blue)
                                  [(#:tests? orig #t) #f]))))
(define steam-fixed
  (package
   (inherit steam)
   (arguments
    (list
     #:modules '((guix build utils))
     #:builder
     #~(begin
         (use-modules (guix build utils))
         (let* ((out (assoc-ref %outputs "out"))
                (internal-target (string-append (assoc-ref %build-inputs "fhs-internal")
                                                "/sbin/fhs-internal"))
                (internal-dest (string-append out "/sbin/fhs-internal"))
                (manifest-target (assoc-ref %build-inputs "fhs-manifest"))
                (manifest-dest (string-append out "/etc/nonguix-container-manifest.scm"))
                (wrapper-target (assoc-ref %build-inputs "fhs-wrapper"))
                (wrapper-dest (string-append out "/bin/steam")))
           (mkdir-p (string-append out "/sbin"))
           (mkdir-p (string-append out "/etc"))
           (mkdir-p (string-append out "/bin"))
           (symlink internal-target internal-dest)
           (symlink manifest-target manifest-dest)
           (copy-file wrapper-target wrapper-dest)
           (chmod wrapper-dest #o644)
           (substitute* wrapper-dest
                        (("\\(find-files xdg-runtime \"pipewire\"\\)")
                         "(filter (lambda (f) (file-exists? f)) (list (string-append xdg-runtime \"/pipewire-0\") (string-append xdg-runtime \"/pipewire-0.lock\") (string-append xdg-runtime \"/pipewire-0-manager\") (string-append xdg-runtime \"/pipewire-0-manager.lock\")))"))
           (chmod wrapper-dest #o555)
           (symlink (string-append (assoc-ref %build-inputs "wrap-package") "/share")
                    (string-append out "/share"))))))))
