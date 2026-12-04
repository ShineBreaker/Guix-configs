;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT

;; 软件板块：包集合的分组与“添加”的默认落点。
(guix-center-module
 (id 'software)
 (group 'config)
 (order 10)
 (title (zh-CN "软件") (en "Software"))
 (icon "package")
 (attach-to 'config)
 (collections
  (list (packages (file "modules/packages/home-user.scm")
                  (define '%home-user-packages)
                  (title (zh-CN "日常应用"))
                  (default #t))
        (packages (file "modules/packages/home-desktop.scm")
                  (define '%home-desktop-packages)
                  (title (zh-CN "桌面应用")))
        (packages (file "modules/packages/home-terminal.scm")
                  (define '%home-terminal-packages)
                  (title (zh-CN "终端应用")))
        (packages (file "modules/packages/home-devtools.scm")
                  (define '%home-devtools-packages)
                  (title (zh-CN "开发工具")))
        (packages (file "modules/packages/custom.scm")
                  (define '%home-custom-packages)
                  (title (zh-CN "定制包")))
        (packages (file "modules/system/kernel.scm")
                  (define '%system-firmware)
                  (title (zh-CN "固件")))
        (packages (file "modules/system/kernel.scm")
                  (define '%system-kernel-loadable-modules)
                  (title (zh-CN "内核模块"))))))
