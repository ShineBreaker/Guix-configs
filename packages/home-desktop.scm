;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; packages/home-desktop.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu packages))

;; 桌面包清单
;; 桌面环境、主题、字体与剪贴板等图形会话软件包规格。
(define %home-desktop-packages
  (specifications->packages '(                              "adw-gtk3-theme"
                              "bibata-cursor-theme"
                              "cliphist"
                              "clipnotify"
                              "dex"
                              "disktree-bin"
"font-awesome"
                              "font-google-noto-emoji"
                              "font-lxgw-neozhisong"
                              "font-maple-font-nf-cn"
                              "glib:bin"
                              "hicolor-icon-theme"
                              "kvantum"
                              "kvantum-qt5"
                              "lxqt-archiver"
                              "lxqt-menu-data"
                              "niricapture"
                              "nosd-helpers"
                              "oo7"
                              "papirus-icon-theme"
                              "pcmanfm-qt"
                              "qt5ct"
                              "qt6ct"
                              "qtsvg"
                              "rofi"
                              "solaar"
                              "wl-clipboard"
                              "xclip"
                              "xdg-desktop-portal-gnome"
                              "xdg-desktop-portal-gtk"
                              "xdg-utils"
                              "xprop"
                              "xvfb-run")))
