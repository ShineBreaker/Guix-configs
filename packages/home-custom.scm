;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; packages/home-custom.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu packages))

;; 上游版本滞后或需针对本机打补丁时派生的自定义包，按服务域分组拼装。
;; blue-fix 与 steam-fixed 是替换包变量（继承同名频道包、构建不同，
;; 规格字符串解析不到它们，只能变量引用）；fprintd-next 是频道导出，走规格。
(define %home-custom-packages
  (append (list blue-fix)
          (specifications->packages '("fprintd-next"))
          (list steam-fixed)))
