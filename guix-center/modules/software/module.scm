;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT

;; 软件板块：包集合的分组与“添加”的默认落点。
;;
;; 末尾两个集合（%system-firmware、%system-kernel-loadable-modules）是系统层的
;; strings 集合，不是可安装的应用包：固件与内核模块由机器硬件决定，不进在线目录。
;; 它们仍挂在本板块：guix-center 没有承载系统级集合的板块。系统页只渲染字段
;; （scalar），软件页只渲染 kind=packages 的集合，服务页只收服务集合，现有三个
;; 说明书里也没有内核归属的板块。出现内核板块后这两个集合随之迁走。
(guix-center-module
 (id 'software)
 (group 'config)
 (order 10)
 (title (zh-CN "软件") (en "Software"))
 (icon "package")
 (attach-to 'config)
 (collections
  (list (packages (file "packages/home-user.scm")
                  (define '%home-user-packages)
                  (title (zh-CN "日常应用"))
                  (default #t))
        (packages (file "packages/home-desktop.scm")
                  (define '%home-desktop-packages)
                  (title (zh-CN "桌面应用")))
        (packages (file "packages/home-terminal.scm")
                  (define '%home-terminal-packages)
                  (title (zh-CN "终端应用")))
        (packages (file "packages/home-devtools.scm")
                  (define '%home-devtools-packages)
                  (title (zh-CN "开发工具")))
        (packages (file "packages/home-custom.scm")
                  (define '%home-custom-packages)
                  (title (zh-CN "定制包")))
        (strings (file "lib/system/kernel.scm")
                 (define '%system-firmware)
                 (title (zh-CN "固件")))
        (strings (file "lib/system/kernel.scm")
                 (define '%system-kernel-loadable-modules)
                 (title (zh-CN "内核模块"))))))
