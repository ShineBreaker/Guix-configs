;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT

;; 内核板块：attach-to section。固件与内核可加载模块由机器硬件决定，
;; 不是可安装的应用包，不进在线目录，因此与软件页分开。
(guix-center-module
 (id 'kernel)
 (group 'config)
 (order 25)
 (title (zh-CN "内核") (en "Kernel"))
 (icon "cpu")
 (attach-to 'section)
 (collections
  (list (strings (file "lib/system/kernel.scm")
                 (define '%system-firmware)
                 (title (zh-CN "固件")))
        (strings (file "lib/system/kernel.scm")
                 (define '%system-kernel-loadable-modules)
                 (title (zh-CN "内核模块"))))))
