;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT

(use-modules (gnu packages))

;; 自定义包清单
;; 上游版本滞后或需针对本机打补丁时派生的自定义包，按服务域分组拼装。
(define %home-custom-packages
  (append (list blue-fix)
          (specifications->packages '("fprintd-next"))
          (list steam-fixed)))
