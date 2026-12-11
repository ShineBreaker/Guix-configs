;;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;;
;;; SPDX-License-Identifier: MIT

;; 引导依赖
;; 用法：guix time-machine -C channel.lock -- shell -m manifest.scm；锁定频道（含 bluebox）提供 blue
(specifications->manifest '("blue"))
