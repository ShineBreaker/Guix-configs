;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/home/fonts.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu home services fontutils))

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
