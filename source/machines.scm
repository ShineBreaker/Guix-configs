;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT

;; 兼容入口：实现已迁到 modules/machines.scm 与 modules/machines/<id>.scm。
;; 旧 org tangle（source/config.org）与 information.scm 的兜底仍按本路径 load。

(load (string-append (dirname (current-filename)) "/../modules/machines.scm"))
