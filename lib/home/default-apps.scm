;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/home/default-apps.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu home services)
             (guix gexp)
             (ice-9 match)
             (srfi srfi-1))

;; 默认应用表
;; XDG 默认应用表渲染成 INI 部署到 ~/.local/share/applications/mimeapps.list，不放 ~/.config/mimeapps.list：后者是 osu!lazer 注册 scheme handler 时的运行时整写位，软链会被替换成只含 scheme handler 的实体文件，浏览器与文件管理器的默认项随之丢失。data 目录这份位次更低、应用不写它，两份叠加后 scheme handler 归运行时层，其余类型归本表。按 (desktop 文件 MIME 类型…) 分组声明，append-map 配 match-lambda 翻转成 mime . desktop 对。
(define %home-default-apps-services
  (let ((defaults (append-map (match-lambda
                                [(desktop . mimes) (map (lambda (mime)
                                                          (cons mime desktop))
                                                        mimes)])
                              '(("zen.desktop" "x-scheme-handler/http"
                                 "x-scheme-handler/https"
                                 "x-scheme-handler/about"
                                 "x-scheme-handler/chrome"
                                 "x-scheme-handler/unknown"
                                 "text/html"
                                 "application/xhtml+xml")
                                ("pcmanfm-qt.desktop" "inode/directory")
                                ("org.nomacs.ImageLounge.desktop" "image/png"
                                 "image/jpeg"
                                 "image/gif"
                                 "image/webp"
                                 "image/bmp"
                                 "image/tiff"
                                 "image/svg+xml"
                                 "image/avif"
                                 "image/heif"
                                 "image/jxl"
                                 "image/vnd.microsoft.icon"
                                 "image/x-eps"
                                 "image/x-portable-bitmap"
                                 "image/x-portable-graymap"
                                 "image/x-portable-pixmap")
                                ("vlc.desktop" "video/mp4"
                                 "video/webm"
                                 "video/mpeg"
                                 "video/x-matroska"
                                 "application/x-matroska"
                                 "audio/x-matroska"
                                 "video/vnd.avi"
                                 "video/x-flv"
                                 "video/quicktime"
                                 "video/x-ms-wmv"
                                 "application/vnd.ms-asf"
                                 "video/mp2t"
                                 "video/3gpp"
                                 "audio/mpeg"
                                 "audio/ogg"
                                 "application/ogg"
                                 "audio/x-vorbis+ogg"
                                 "audio/x-opus+ogg"
                                 "audio/opus"
                                 "audio/flac"
                                 "audio/vnd.wave"
                                 "audio/x-wav"
                                 "audio/aac"
                                 "audio/x-m4a"
                                 "audio/x-mpegurl"
                                 "application/vnd.apple.mpegurl")
                                ("emacsclient.desktop" "text/plain"
                                 "text/org"
                                 "text/markdown"
                                 "text/javascript"
                                 "application/javascript"
                                 "text/x-scheme"
                                 "text/x-emacs-lisp"
                                 "text/csv"
                                 "text/css"
                                 "text/x-nix"
                                 "text/x-zig"
                                 "text/x-lua"
                                 "application/x-gdscript"
                                 "application/x-fishscript"
                                 "text/x-go"
                                 "text/x-cmake"
                                 "text/x-patch"
                                 "application/x-ipynb+json"
                                 "application/json"
                                 "application/xml"
                                 "application/yaml"
                                 "application/toml"
                                 "application/x-shellscript"
                                 "application/x-desktop"
                                 "text/x-csrc"
                                 "text/x-chdr"
                                 "text/x-c++src"
                                 "text/x-c++hdr"
                                 "text/x-java"
                                 "text/x-python"
                                 "text/rust"
                                 "application/pdf"
                                 "x-scheme-handler/org-protocol")
                                ("org.keepassxc.KeePassXC.desktop"
                                 "application/x-keepass2")
                                ("xarchiver.desktop" "application/zip"
                                 "application/x-tar"
                                 "application/gzip"
                                 "application/x-compressed-tar"
                                 "application/x-xz"
                                 "application/x-xz-compressed-tar"
                                 "application/x-bzip"
                                 "application/x-bzip2-compressed-tar"
                                 "application/zstd"
                                 "application/x-zstd-compressed-tar"
                                 "application/x-7z-compressed"
                                 "application/vnd.rar"
                                 "application/x-java-archive")
                                ("emacsclient-mail.desktop"
                                 "x-scheme-handler/mailto")
                                ("org.telegram.desktop.desktop"
                                 "x-scheme-handler/tg"
                                 "x-scheme-handler/tonsite")
                                ("org.kde.kdeconnect.handler.desktop"
                                 "x-scheme-handler/tel" "x-scheme-handler/sms")
                                ("steam.desktop" "x-scheme-handler/steam"
                                 "x-scheme-handler/steamlink")
                                ("org.prismlauncher.PrismLauncher.desktop"
                                 "x-scheme-handler/curseforge"
                                 "x-scheme-handler/prismlauncher"
                                 "application/x-modrinth-modpack+zip")
                                ("osu!.desktop" "x-scheme-handler/osu"
                                 "application/x-osu-beatmap"
                                 "application/x-osu-beatmap-archive"
                                 "application/x-osu-skin-archive"
                                 "application/x-osu-replay")
                                ("godot.desktop" "application/x-godot-project"
                                 "application/x-godot-scene")
                                ("starecho-handler.desktop"
                                 "x-scheme-handler/starecho.xutryeditor")
                                ("zcode.desktop" "x-scheme-handler/zcode")))))
    
    (list (simple-service 'default-applications home-files-service-type
                          (list (list
                                 ".local/share/applications/mimeapps.list"
                                 (plain-file "mimeapps.list"
                                             (apply string-append
                                              "[Default Applications]\n"
                                              (map (lambda (pair)
                                                     (string-append (car pair)
                                                                    "="
                                                                    (cdr pair)
                                                                    "\n"))
                                                   defaults)))))))))
