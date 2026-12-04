;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/base.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu system nss))

(define %timezone
  "Asia/Shanghai")

(define %host-name
  (machine-required 'host-name))

(define %locale
  "zh_CN.utf8")

(define %name-service-switch
  %mdns-host-lookup-nss)
