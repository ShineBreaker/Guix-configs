;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; packages/home-terminal.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu packages))

(define %home-terminal-packages
  (specifications->packages '( ;; 工具
                               "atuin"
                              "btop"
                              "starship"
                              "tree"

                              ;; 运行器
                              "just"

                              ;; 命令行工具
                              "bat"
                              "du-dust"
                              "eza"
                              "fd"
                              "file"
                              "ripgrep"
                              "fzf"
                              "lolcat"
                              "zoxide")))
