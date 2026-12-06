;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; packages/home-devtools.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu packages))

(define %home-devtools-packages
  (specifications->packages '( ;; 开发环境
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
