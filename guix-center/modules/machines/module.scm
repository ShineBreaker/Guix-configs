;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT

;; 机器板块
;; attach-to section；档案在 machines/<id>.scm，internal/config 只读字符串对，故仅挂系统身份字段
(guix-center-module
 (id 'machines)
 (group 'config)
 (order 30)
 (title (zh-CN "机器") (en "Machine"))
 (icon "cpu")
 (attach-to 'section)
 (settings
  (list (scalar (file "config.scm")
                (define '%system)
                (field 'host-name)
                (title (zh-CN "主机名")))
        (scalar (file "config.scm")
                (define '%system)
                (field 'timezone)
                (title (zh-CN "时区")))
        (scalar (file "config.scm")
                (define '%system)
                (field 'locale)
                (title (zh-CN "区域"))))))
