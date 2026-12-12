;;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;;
;;; SPDX-License-Identifier: MIT

;; build-image.scm — guix system image 产物落地助手
;; 调用方（guix-center/plugins/repo-tools/build-iso）已套 guix time-machine 锁频道；
;; 本脚本自身不锁频道、不需要 sudo。
;; 文档：docs/scripts/repo/build-image.md

(use-modules (ice-9 match)
             (guix build utils)
             (guix scripts system))

(match (command-line)
  [(_ dst arg rest ...)
   (let* ([output
           (with-output-to-string
             (lambda ()
               (apply guix-system "image" arg rest)))]
          [src (string-trim-both output)])
     (unless (and (file-exists? src) (eq? (stat:type (stat src)) 'regular))
       (error "没有取得镜像文件，未写入产物"))
     (mkdir-p (dirname dst))
     (copy-file src dst)
     (make-file-writable dst))]
  [_ (format (current-error-port)
             "usage: guix repl -- build-image.scm DST [IMAGE-ARGS]...\n")
     (exit 1)])
