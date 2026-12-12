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
             ((nongnu packages game-client)
              #:select (steam)))

;; blue 运行时
;; 供 jeans 频道仓库的 blueprint.scm 使用；换用 guile-3.0-latest 并关闭测试，匹配编译缓存的字节码版本。
(define blue-fix
  (package
    (inherit blue)
    ;; 默认 3.0.9 加载 3.0.11 缓存报 incompatible bytecode version；3.0.11 有 fork 前 finalizer 线程问题，使用方 jeans 仓库需自行留意
    (inputs (modify-inputs (package-inputs blue)
              (replace "guile" guile-3.0-latest)))
    (arguments
     (substitute-keyword-arguments (package-arguments blue)
       [(#:tests? orig #t)
        #f]))))

;; steam 包装
;; 重建 FHS 包装脚本，PipeWire 套接字改为显式枚举 pipewire-0 及其锁文件。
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
                 (internal-target (string-append (assoc-ref %build-inputs
                                                            "fhs-internal")
                                                 "/sbin/fhs-internal"))
                 (internal-dest (string-append out "/sbin/fhs-internal"))
                 (manifest-target (assoc-ref %build-inputs "fhs-manifest"))
                 (manifest-dest (string-append out
                                 "/etc/nonguix-container-manifest.scm"))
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
            (symlink (string-append (assoc-ref %build-inputs "wrap-package")
                                    "/share")
                     (string-append out "/share"))))))))
