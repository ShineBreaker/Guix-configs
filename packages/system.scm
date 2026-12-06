;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; packages/system.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu packages))

(define %system-packages
  (append (specifications->packages '( ;; 工具
                                       "7zip"
                                      ;; 网络与连接
                                      "bluez"
                                      ;; 桌面服务
                                      "brightnessctl"
                                      ;; 系统核心组件
                                      "cryptsetup"
                                      "curl"

                                      "dialog"
                                      "fastfetch-minimal"
                                      "fish"
                                      ;; 包管理器
                                      "flatpak"
                                      "flatpak-xdg-utils"

                                      ;; 字体
                                      "font-sarasa-gothic-nerd-sc"
                                      "git"

                                      "gzip"
                                      ;; 命令行
                                      "kitty"
                                      "kitty:terminfo"
                                      "libnotify"
                                      "libsecret"

                                      "mihomo"

                                      "ncurses"
                                      "netcat-openbsd"

                                      ;; 桌面环境
                                      "niri"
                                      "ntfs-3g"
                                      "ouch"
                                      "pinentry"
                                      "power-profiles-daemon"
                                      "poweralertd"

                                      "rtkit"
                                      "smartmontools"

                                      "stow"
                                      "trash-cli"
                                      "unrar"
                                      "unzip"
                                      "wget"
                                      "xwayland-satellite"
                                      "yazi"
                                      "zip")) %base-packages))
