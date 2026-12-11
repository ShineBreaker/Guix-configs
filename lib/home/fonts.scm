;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/home/fonts.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu home services fontutils))

;; 字体回退
;; 扩展 fontconfig 搜索目录与无衬线、衬线、等宽的全局回退。
(define %home-font-services
  (list (simple-service 'extend-fontconfig home-fontconfig-service-type
                        ;; 该目录供没有 XDG_DATA_DIRS 的进程使用；~/.local/share/fonts 由 fontconfig 默认 xdg 前缀覆盖
                        (list "/run/current-system/profile/share/fonts"
                              (let ([emoji "Noto Color Emoji"])
                                `((alias (family "sans-serif")
                                         (prefer (family ,"Sarasa Gothic SC Nerd Font")
                                                 (family ,emoji)))
                                  (alias (family "serif")
                                         (prefer (family ,"LXGW Neo ZhiSong")
                                                 (family ,emoji)))
                                  (alias (family "monospace")
                                         (prefer (family ,"Maple Mono NF CN")
                                                 (family ,"Sarasa Mono SC Nerd Font")
                                                 (family ,emoji)))))))))
