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
;; blue 的 Guile 运行时换成 guile-3.0-latest（3.0.11）并关闭测试，匹配系统 profile 与 blueprint 编译缓存的字节码版本：默认 3.0.9 加载 3.0.11 缓存报 incompatible bytecode version。3.0.11 的 fork 前 finalizer 线程复活问题不影响本仓库的无 fork 用法。
(define blue-fix
  (package
    (inherit blue)
    (inputs (modify-inputs (package-inputs blue)
              (replace "guile" guile-3.0-latest)))
    (arguments
     (substitute-keyword-arguments (package-arguments blue)
       [(#:tests? orig #t)
        #f]))))
;; 重建 steam 的 FHS 包装脚本：PipeWire 套接字探测从 find-files 遍历整个
;; $XDG_RUNTIME_DIR 改为显式枚举 pipewire-0 及其锁文件。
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
