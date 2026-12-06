;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/home/dotfiles.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu home services)
             (gnu home services dotfiles)
             (guix gexp)
             (rosenthal utils file)
             (rosenthal utils packages)
             (gnu packages shells))

(define %home-dotfiles-services
  (list (simple-service 'fish-configs
                                    home-xdg-configuration-files-service-type
                                    (list `("fish/conf.d/10-source.fish" ,(computed-substitution-with-inputs
                                                                           "10-source.fish"
                                                                           (plain-file
                                                                            "10-source.fish"
                                                                            "
              status is-interactive
              and begin
              
              $$bin/atuin$$ init fish | source
              $$bin/direnv$$ hook fish | source
              $$bin/fzf$$ --fish | source
              $$bin/zoxide$$ init fish | source
              $$bin/starship$$ init fish | source
              enable_transience
              
              end
              ")
                                                                           (specs->pkgs
                                                                            "atuin"
                                                                            "direnv"
                                                                            "fzf"
                                                                            "starship"
                                                                            "zoxide")))
                                          `("fish/functions/fenv.main.fish" ,(file-append
                                                                              fish-foreign-env
                                                                              "/share/fish/functions/fenv.main.fish"))
                                          `("fish/functions/fenv.fish" ,(file-append
                                                                         fish-foreign-env
                                                                         "/share/fish/functions/fenv.fish"))))))

;; 静态配置包
;; 用 Guix Home 的 home-dotfiles-service-type（Stow 布局）部署 dotfiles/immutable/ 下六个静态配置包，软链一律指向 /gnu/store 的只读副本，应用运行期改不动源文件。excluded 覆盖编辑器临时文件、VCS 与构建缓存、锁定文件与 fcitx5 运行期产物。
(define %home-dotfiles-links
  (list (service home-dotfiles-service-type
                             (home-dotfiles-configuration
                              (directories '("../../dotfiles/immutable"))
                              (layout 'stow)
                              (packages '("agents"
                                          "desktop"
                                          "nosdshell"
                                          "system"
                                          "terminal"
                                          "utilities"))
                              (excluded '(".*\\.swp"
                                          "AGENTS\\.md"
                                          "LICENSE"
                                          "README\\.md"
                                          "\\.agents/workfile($|/.*)"
                                          "\\.git"
                                          "\\.github"
                                          "\\.gitignore"
                                          "\\.mypy_cache($|/.*)"
                                          "\\.venv($|/.*)"
                                          "__pycache__($|/.*)"
                                          "bun\\.lock"
                                          "fcitx5/conf/cached_layouts"
                                          "fcitx5/crash\\.log"
                                          "uv\\.lock"))))))
