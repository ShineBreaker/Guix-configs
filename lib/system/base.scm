;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/base.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu system nss))

;; 系统时区
;; 固定为上海时区
(define %timezone
  "Asia/Shanghai")

;; 主机名
;; 取自机器配置的 host-name
(define %host-name
  (machine-required 'host-name))

;; 系统语言
;; 简体中文 UTF-8
(define %locale
  "zh_CN.utf8")

;; 名称服务切换
;; 启用 mDNS 主机名解析
(define %name-service-switch
  %mdns-host-lookup-nss)
