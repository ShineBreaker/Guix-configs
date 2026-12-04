;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/home/fonts.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu home services fontutils))

;; 扩展 fontconfig 搜索目录与全局回退：无衬线 Sarasa Gothic SC Nerd Font、衬线
;; LXGW Neo ZhiSong、等宽 Maple Mono NF CN（Sarasa Mono SC Nerd Font 兜底）、Emoji
;; Noto Color Emoji。额外目录只留 /run/current-system/profile/share/fonts 给没有
;; XDG_DATA_DIRS 的进程；~/.local/share/fonts 由 fontconfig 默认的 xdg 前缀覆盖。
(define %home-font-services
  (list (simple-service 'extend-fontconfig home-fontconfig-service-type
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
