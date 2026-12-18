;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; packages/system.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu packages))

;; 系统包清单
;; 系统 profile 的软件包规格及自定义补充包。
(define %system-packages
  (append (specifications->packages '("7zip"
                                      "bluez"
                                      "brightnessctl"
                                      "cryptsetup"
                                      "curl"
                                      "dialog"
                                      "fastfetch-minimal"
                                      "fish"
                                      "flatpak"
                                      "flatpak-xdg-utils"
                                      "font-sarasa-gothic-nerd-sc"
                                      "git"
                                      "gzip"
                                      "kitty"
                                      "kitty:terminfo"
                                      "libnotify"
                                      "libsecret"
                                      "mihomo"
                                      "ncurses"
                                      "netcat-openbsd"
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
                                      "zip"
                                      "clevis"
                                      "sbctl"
                                      "tpm2-tools"
                                      "chrony")) %base-packages))
