;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/home/default-apps.scm — MIME 默认应用映射。

(use-modules (gnu home services)
             (guix gexp)
             (ice-9 match)
             (srfi srfi-1))

;; 默认应用表
;; XDG 默认应用表按 desktop 文件分组，渲染成 mimeapps.list。
(define %home-default-apps-services
  (let ((defaults (append-map (match-lambda
                                [(desktop . mimes) (map (lambda (mime)
                                                          (cons mime desktop))
                                                        mimes)])
                              ;; 分组声明 (desktop MIME…)，match-lambda 翻转成 mime . desktop 对
                              '(("zen.desktop" "x-scheme-handler/http"
                                 "x-scheme-handler/https"
                                 "x-scheme-handler/about"
                                 "x-scheme-handler/chrome"
                                 "x-scheme-handler/unknown"
                                 "text/html"
                                 "application/xhtml+xml")
                                ("com.thisisgm.flea.desktop" "inode/directory")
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
                                ("neomacs.desktop" "text/plain"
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
                                ("peazip.desktop" "application/zip"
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
                                ("neomacs-mail.desktop"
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
                                ("starecho-handler.desktop"
                                 "x-scheme-handler/starecho.xutryeditor")
                                ("zcode.desktop" "x-scheme-handler/zcode")))))
    
    (list (simple-service 'default-applications home-files-service-type
                          ;; 部署到 data 目录而非 ~/.config：后者被 osu!lazer 运行时整写会丢默认项，两份叠加后 scheme handler 归运行时层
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
                                                   defaults))))
                                (list
                                 ".local/share/applications/neomacs-mail.desktop"
                                 (plain-file "neomacs-mail.desktop"
                                             "[Desktop Entry]\nType=Application\nName=Neomacs (Mail)\nComment=Compose mail in Neomacs\nExec=neomacsclient --alternate-editor= --eval \"(message-mailto (pop server-eval-args-left))\" %u\nIcon=neomacs\nNoDisplay=true\nTerminal=false\nCategories=Network;Email;\nMimeType=x-scheme-handler/mailto;\n")))))))
