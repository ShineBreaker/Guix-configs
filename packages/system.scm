;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; packages/system.scm — 系统 profile 软件包清单。

(use-modules (gnu packages))

;; 系统包清单
;; 系统 profile 的软件包规格及自定义补充包。
(define %system-packages
  (append (specifications->packages '("7zip"
                                      "bluez"
                                      "brightnessctl"
                                      "chrony"
                                      "clevis"
                                      "cryptsetup"
                                      "curl"
                                      "dialog"
                                      "fastfetch-minimal"
                                      "fish"
                                      "flatpak"
                                      "flatpak-xdg-utils"
                                      "font-sarasa-gothic-nerd-sc"
                                      "git"
                                      "guile-json"
                                      "gzip"
                                      "kitty"
                                      "kitty:terminfo"
                                      "libnotify"
                                      "libsecret"
                                      "ncurses"
                                      "netcat-openbsd"
                                      "niri"
                                      "ouch"
                                      "pinentry"
                                      "poweralertd"
                                      "sbctl"
                                      "smartmontools"
                                      "stow"
                                      "tpm2-tools"
                                      "trash-cli"
                                      "unrar"
                                      "unzip"
                                      "wget"
                                      "xwayland-satellite"
                                      "zip")) %base-packages))
