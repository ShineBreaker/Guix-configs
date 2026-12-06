;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; packages/home-user.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu packages))

(define %home-user-packages
  (specifications->packages '( ;; 浏览器 & 插件
                               "ungoogled-chromium-wayland"
                              "zen-browser-bin"

                              ;; 解码器
                              "gstreamer"
                              "gst-plugins-base"
                              "gst-plugins-good"
                              "gst-plugins-bad"
                              "gst-plugins-ugly"

                              ;; 影音
                              "nomacs"
                              "obs"
                              "vlc"

                              ;; 生产力工具
                              "filezilla"
                              "keepassxc"
                              "kdeconnect"
                              "officecli-bin"
                              "rayburst-bin"

                              ;; 虚拟化
                              "distrobox-se"
                              "freerdp@3"
                              "libguestfs"
                              "libvirt"
                              "looking-glass-client"
                              "podman"
                              "podman-compose"
                              "qemu"
                              "spice"
                              "virt-manager"
                              "waydroid"
                              "waydroid-helper-se"
                              "winapps"
                              "winetricks"

                              ;; 娱乐
                              "gamemode"
                              "gamescope"
                              "lzsync"
                              "mangohud"

                              "ez2lazer-bin"
                              "g0v0-bin"
                              "osu-lazer-bin"

                              "prismlauncher-dolly"

                              ;; 命令行工具
                              "age"
                              "agenote"
                              "grim"
                              "mesa-utils"
                              "pinentry-qt"

                              ;; TLS 证书
                              "nss-certs"
                              "logisim-evolution-bin"
                              "hmcl-bin")))
