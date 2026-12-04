;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; packages/system.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu packages))

(define %system-packages
  (append
     (specifications->packages
      '(;; 系统核心组件
        "cryptsetup"
        "dialog"
        "ncurses"
        "pinentry"
        "rtkit"
     
        ;; 网络与连接
        "bluez"
        "curl"
        "mihomo"
        "netcat-openbsd"
        "wget"
     
        ;; 桌面环境
        "niri"
        "xwayland-satellite"
     
        ;; 桌面服务
        "brightnessctl"
        "libsecret"
        "power-profiles-daemon"
        "poweralertd"
        "trash-cli"
     
        ;; 字体
        "font-sarasa-gothic-nerd-sc"
     
        ;; 命令行
        "kitty"
        "kitty:terminfo"
     
        "fastfetch-minimal"
        "fish"
        "git"
        "ouch"
        "stow"
        "yazi"
     
        ;; 包管理器
        "flatpak"
        "flatpak-xdg-utils"
     
        ;; 工具
        "7zip"
        "gzip"
        "libnotify"
        "ntfs-3g"
        "smartmontools"
        "unrar"
        "unzip"
        "zip"))
     %base-packages))
