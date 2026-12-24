;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/base.scm — 时区、主机名、语言与 NSS 配置。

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
;; hosts 仅走 files、mdns_minimal（NOTFOUND=return）与 dns，保留 .local 解析并避免尾部 mdns 超时
(define %name-service-switch
  (name-service-switch
   (hosts (list %files
                (name-service
                 (name "mdns_minimal")
                 (reaction (lookup-specification (not-found => return))))
                %dns))))
