;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; packages/home-terminal.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu packages))

;; 终端包清单
;; 命令行日常工具的软件包规格。
(define %home-terminal-packages
  (specifications->packages '("atuin"
                              "bat"
                              "btop"
                              "du-dust"
                              "eza"
                              "fd"
                              "file"
                              "fzf"
                              "just"
                              "lolcat"
                              "ripgrep"
                              "starship"
                              "tree"
                              "zoxide"
                              "herdr-app-bin"
                              "herdr-core-bin")))
