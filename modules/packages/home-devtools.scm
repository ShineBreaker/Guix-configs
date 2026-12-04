;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; modules/packages/home-devtools.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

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

(define %home-devtools-packages
  (specifications->packages
               '(;; 开发环境
                 "ccls"
                 "clang"
                 "ditaa"
                 "go"
                 "figlet"
                 "graphviz"
                 "jdtls-bin"
                 "jupyter"
                 "node"
                 "openjdk"
                 "plantuml"
                 "python"
                 "rust"
                 "sbcl"
                 "zig"
              
                 ;; LSP & Formatter
                 "biome-bin"
                 "guile-ares-rs"
                 "guile-lsp-server"
                 "gopls"
                 "kotlin-language-server"
                 "lua-language-server"
                 "nixfmt"
                 "node-t1ckbase-vscode-langservers-extracted"
                 "omnisharp"
                 "package-version-server"
                 "python-lsp-black"
                 "rust-analyzer"
                 "shfmt"
                 "typescript-language-server"
                 "yq"
                 "zig-zls"
              
                 ;; 编辑器
                 "openidea-bin"
                 "wu-bin"
              
                 ;; 数据库
                 "dbx-bin"
                 "sqlite"
              
                 ;; 环境管理
                 "bubblewrap"
                 "bun-bin"
                 "direnv"
                 "sdkmanager"
                 "pnpm-bin"
                 "uv"
              
                 ;; 构造工具
                 "gcc-toolchain"
                 "gradle"
                 "make"
                 "node-gyp-build"
                 "pkg-config"
              
                 ;; AI Agent
                 "cindy-cn-bin"
                 "claude-code"
                 "codex-bin"
                 "cua-driver-bin"
                 "magpie-bin"
                 "orca-ide-bin"
                 "pi-bin"
              
                 ;; Android
                 "adb"
                 "fastboot"
              
                 ;; 工具
                 "gh"
                 "guile-json"
                 "jq"
                 "pandoc"
                 "prettier-bin"
                 "reuse"
                 "squashfs-tools"
                 "strace"
                 "texlive-scheme-basic"
                 "xxd"
              
                 ;; 版本管理
                 "gitui"
                 "git-credential-keepassxc"
                 "git-filter-repo"
                 "git-lfs"
              
                 ;; 拼写检查
                 "aspell"
                 "aspell-dict-en"
                 "miscfiles")))
