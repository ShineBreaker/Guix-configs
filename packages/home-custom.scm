;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; packages/home-custom.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (jeans packages hardware))

(define %home-custom-packages
  (list blue-fix
                    fprintd-next
                    steam-fixed))
