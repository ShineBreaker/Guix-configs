;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; packages/home-user.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu packages))

;; 用户应用包清单
;; 用户日常图形与网络应用的软件包规格。
(define %home-user-packages
  (specifications->packages '(                              "age"
                              "agenote"
                              "distrobox-se"
                              "ez2lazer-bin"
                              "filezilla"
                              "freerdp@3"
                              "g0v0-bin"
                              "gamemode"
                              "gamescope"
                              "grim"
                              "gst-plugins-bad"
                              "gst-plugins-base"
                              "gst-plugins-good"
                              "gst-plugins-ugly"
                              "gstreamer"
                              "guix-center"
                              "hmcl-bin"
                              "kdeconnect"
                              "keepassxc"
                              "libguestfs"
                              "libvirt"
                              "logisim-evolution-bin"
                              "looking-glass-client"
                              "lzsync"
                              "mangohud"
                              "mesa-utils"
                              "nomacs"
                              "nss-certs"
                              "obs"
                              "officecli-bin"
                              "osu-lazer-bin"
                              "pinentry-qt"
                              "podman"
                              "podman-compose"
                              "prismlauncher-dolly"
                              "qemu"
                              "rayburst-bin"
                              "spice"
"ungoogled-chromium-wayland"
                              "virt-manager"
                              "vlc"
                              "waydroid"
                              "waydroid-helper-se"
                              "winapps"
                              "winetricks"
                              "zen-browser-bin")))
