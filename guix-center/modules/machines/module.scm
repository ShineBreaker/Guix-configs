;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT

;; 机器板块：attach-to section。每台机器的档案在 modules/machines/<id>.scm，
;; 选择器在 modules/machines.scm。档案是符号键的值表，混合数字/符号/列表，
;; 当前 internal/config 的 alist 模型只读 ("k" . "v") 字符串对，因此这里先挂
;; 系统身份字段；键值表集合待模型支持非字符串值后启用。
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
