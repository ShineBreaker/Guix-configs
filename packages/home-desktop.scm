;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; packages/home-desktop.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu packages))

(define %home-desktop-packages
  (specifications->packages '( ;; 字体
                               "font-awesome"
                              "font-google-noto-emoji"
                              "font-lxgw-neozhisong"
                              "font-maple-font-nf-cn"

                              ;; 工具
                              "cliphist"
                              "clipnotify"
                              "dex"
                              "niricapture"
                              "rofi"
                              "solaar"
                              "wl-clipboard"
                              "xclip"
                              "xprop"
                              "xvfb-run"

                              ;; 文件管理
                              "disktree-bin"
                              "lxqt-archiver"
                              "lxqt-menu-data"
                              "pcmanfm-qt"

                              ;; XDG 相关组件
                              "nosd-helpers"
                              "glib:bin"
                              "oo7"
                              "xdg-desktop-portal-gnome"
                              "xdg-desktop-portal-gtk"
                              "xdg-utils"

                              ;; 主题
                              "adw-gtk3-theme"
                              "bibata-cursor-theme"
                              "hicolor-icon-theme"
                              "papirus-icon-theme"

                              ;; QT框架相关
                              "qt5ct"
                              "qt6ct"
                              "kvantum"
                              "kvantum-qt5"
                              "qtsvg")))
