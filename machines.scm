;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; machines.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

;; 机器选择
;; 每机一份 machines/<id>.scm；本文件在 (use-modules …) 之前 load，必须是纯 Guile
(define %machine-id
  "redmibook-laptop")

(load (string-append (dirname (current-filename)) "/machines/" %machine-id
                     ".scm"))

;; 可选字段访问
;; 档案缺字段时返回 default；不传 default 则返回 #f
(define* (machine-ref key
                      #:optional default)
  (let ([pair (assq key %machine)])
    (if pair
        (cdr pair) default)))

;; 必填字段访问
;; 缺失即报错，避免静默拿到 #f 后构建出畸形配置
(define (machine-required key)
  (let ([value (machine-ref key)])
    (unless value
      (error "machines.scm: 机器档案缺少必填字段" key
             "（档案 id：" %machine-id "）")) value))
