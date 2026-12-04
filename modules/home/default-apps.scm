;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; modules/home/default-apps.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (bluebox packages blue)

             (gnu)
             (gnu home)
             (gnu home services)
             (gnu home services desktop)
             (gnu home services dotfiles)
             (gnu home services fontutils)
             (gnu home services gnupg)
             (gnu home services niri)
             (gnu home services shells)
             (gnu home services shepherd)
             (gnu home services sound)
             (gnu home services syncthing)
             (gnu home services xdg)
             (gnu packages admin)
             (gnu packages bash)
             (gnu packages freedesktop)
             (gnu packages guile)
             (gnu packages image)
             (gnu packages package-management)
             (gnu packages version-control)
             ((gnu packages power) #:hide (tuned))
             (gnu packages rust-apps)
             ((gnu packages video) #:select (kvmfr-linux-module))
             (gnu services)
             (gnu services linux)
             ((gnu services desktop) #:select (kanata-service-type kanata-configuration))
             (gnu services networking)
             (gnu services shepherd)
             (gnu system accounts)
             (gnu system nss)
             (gnu system pam)

             (guix channels)
             (guix download)
             (guix gexp)
             (guix git-download)
             (guix modules)
             (guix packages)
             (guix utils)

             (ice-9 match)

             (jeans home services desktop)
             (jeans home services emacs-xyz)
             (jeans home services hardware)
             (jeans home services telemetry)
             (jeans home services tools)
             (jeans packages android)
             (jeans packages desktop)
             (jeans packages emacs-xyz)
             (jeans packages hardware)
             (jeans packages java)
             (jeans services android)
             (jeans services hardware)
             (jeans services nix-ld)
             (jeans services tools)

             (nosd home services desktop)

             (nongnu packages firmware)
             (nongnu packages linux)
             (nongnu system linux-initrd)

             (rosenthal bootloader limine)
             (rosenthal home services desktop)
             (rosenthal packages networking)
             (rosenthal packages wm)
             (rosenthal services base)
             (rosenthal services desktop)
             (rosenthal services games)
             (rosenthal services networking)
             (rosenthal services shellutils)
             (rosenthal utils file)
             (rosenthal utils packages)

             (srfi srfi-1))

(use-package-modules android
                     base
                     commencement
                     compression
                     cups
                     fcitx5
                     firmware
                     freedesktop
                     games
                     gl
                     glib
                     gnome
                     gnupg
                     gnustep
                     golang-crypto
                     gstreamer
                     hardware
                     java
                     kde-internet
                     linux
                     multiprecision
                     nss
                     package-management
                     polkit
                     rust-apps
                     shells
                     tls
                     video
                     webkit
                     window-management
                     xdisorg)

(use-service-modules authentication
                     containers
                     databases
                     dbus
                     desktop
                     dns
                     guix
                     linux
                     pam-mount
                     pm
                     shepherd
                     sound
                     ssh
                     sysctl
                     virtualization
                     xorg)

(use-modules ((nongnu packages game-client) #:select (steam)))

(define %home-default-apps-services
  (let ((defaults
                      (append-map
                       (match-lambda
                         [(desktop . mimes)
                          (map (lambda (mime) (cons mime desktop)) mimes)])
                       '(("zen.desktop"
                          "x-scheme-handler/http" "x-scheme-handler/https"
                          "x-scheme-handler/about" "x-scheme-handler/chrome"
                          "x-scheme-handler/unknown"
                          "text/html" "application/xhtml+xml")
                         ("pcmanfm-qt.desktop"
                          "inode/directory")
                         ("org.nomacs.ImageLounge.desktop"
                          "image/png" "image/jpeg" "image/gif" "image/webp"
                          "image/bmp" "image/tiff" "image/svg+xml" "image/avif"
                          "image/heif" "image/jxl" "image/vnd.microsoft.icon"
                          "image/x-eps" "image/x-portable-bitmap"
                          "image/x-portable-graymap" "image/x-portable-pixmap")
                         ("vlc.desktop"
                          "video/mp4" "video/webm" "video/mpeg" "video/x-matroska"
                          "application/x-matroska" "audio/x-matroska"
                          "video/vnd.avi" "video/x-flv" "video/quicktime"
                          "video/x-ms-wmv" "application/vnd.ms-asf" "video/mp2t"
                          "video/3gpp" "audio/mpeg" "audio/ogg"
                          "application/ogg" "audio/x-vorbis+ogg"
                          "audio/x-opus+ogg" "audio/opus" "audio/flac"
                          "audio/vnd.wave" "audio/x-wav" "audio/aac"
                          "audio/x-m4a" "audio/x-mpegurl"
                          "application/vnd.apple.mpegurl")
                         ("neomacs.desktop"
                          "text/plain" "text/org" "text/markdown"
                          "text/javascript" "application/javascript"
                          "text/x-scheme" "text/x-emacs-lisp" "text/csv"
                          "text/css" "text/x-nix" "text/x-zig" "text/x-lua"
                          "application/x-gdscript" "application/x-fishscript"
                          "text/x-go" "text/x-cmake" "text/x-patch"
                          "application/x-ipynb+json" "application/json"
                          "application/xml" "application/yaml" "application/toml"
                          "application/x-shellscript" "application/x-desktop"
                          "text/x-csrc" "text/x-chdr" "text/x-c++src"
                          "text/x-c++hdr" "text/x-java" "text/x-python"
                          "text/rust" "application/pdf"
                          "x-scheme-handler/org-protocol")
                         ("org.keepassxc.KeePassXC.desktop"
                          "application/x-keepass2")
                         ("xarchiver.desktop"
                          "application/zip" "application/x-tar"
                          "application/gzip" "application/x-compressed-tar"
                          "application/x-xz" "application/x-xz-compressed-tar"
                          "application/x-bzip" "application/x-bzip2-compressed-tar"
                          "application/zstd" "application/x-zstd-compressed-tar"
                          "application/x-7z-compressed" "application/vnd.rar"
                          "application/x-java-archive")
                         ("org.telegram.desktop.desktop"
                          "x-scheme-handler/tg" "x-scheme-handler/tonsite")
                         ("org.kde.kdeconnect.handler.desktop"
                          "x-scheme-handler/tel" "x-scheme-handler/sms")
                         ("steam.desktop"
                          "x-scheme-handler/steam" "x-scheme-handler/steamlink")
                         ("org.prismlauncher.PrismLauncher.desktop"
                          "x-scheme-handler/curseforge"
                          "x-scheme-handler/prismlauncher"
                          "application/x-modrinth-modpack+zip")
                         ("osu!.desktop"
                          "x-scheme-handler/osu" "application/x-osu-beatmap"
                          "application/x-osu-beatmap-archive"
                          "application/x-osu-skin-archive"
                          "application/x-osu-replay")
                         ("godot.desktop"
                          "application/x-godot-project" "application/x-godot-scene")
                         ("starecho-handler.desktop"
                          "x-scheme-handler/starecho.xutryeditor")
                         ("zcode.desktop"
                          "x-scheme-handler/zcode")))))
              
                (list (simple-service 'default-applications
                                      home-files-service-type
                                      (list (list ".local/share/applications/mimeapps.list"
                                                  (plain-file "mimeapps.list"
                                                              (apply string-append
                                                                     "[Default Applications]\n"
                                                                     (map (lambda (pair)
                                                                            (string-append (car pair) "="
                                                                                           (cdr pair) "\n"))
                                                                          defaults)))))))))
