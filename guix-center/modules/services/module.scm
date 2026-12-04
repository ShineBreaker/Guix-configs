;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT

;; 服务板块：服务集合的分组与“添加”的默认落点。
(guix-center-module
 (id 'services)
 (group 'config)
 (order 20)
 (title (zh-CN "服务") (en "Services"))
 (icon "server")
 (attach-to 'config)
 (collections
  (list (services (file "modules/home/services.scm")
                  (define '%home-tool-services)
                  (title (zh-CN "用户服务"))
                  (default #t))
        (services (file "modules/system/kernel.scm")
                  (define '%system-sysctl-services)
                  (title (zh-CN "内核参数服务")))
        (services (file "modules/system/networking.scm")
                  (define '%system-static-networking)
                  (title (zh-CN "静态网络")))
        (services (file "modules/system/virtualization.scm")
                  (define '%system-virtualization-services)
                  (title (zh-CN "虚拟化")))
        (services (file "modules/system/users.scm")
                  (define '%system-pam-limits)
                  (title (zh-CN "PAM 限制")))
        (services (file "modules/system/substitutes.scm")
                  (define '%system-substitute-services)
                  (title (zh-CN "替代镜像"))))))
