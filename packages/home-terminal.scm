;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; packages/home-terminal.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu packages))

(define %home-terminal-packages
  (specifications->packages '("atuin"
                              "bat"
                              "btop"
                              "du-dust"
                              "eza"
                              "fd"
                              "file"
                              "fzf"
                              "herdr-bin"
                              "just"
                              "lolcat"
                              "ripgrep"
                              "starship"
                              "tree"
                              "zoxide")))
