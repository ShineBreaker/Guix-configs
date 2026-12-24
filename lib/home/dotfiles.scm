;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT

(use-modules (gnu home services)
             (gnu home services dotfiles)
             (guix gexp)
             (rosenthal utils file)
             (rosenthal utils packages)
             (gnu packages shells))

;; 配置文件服务
;; Home 的 fish 配置与 dotfiles 静态包部署服务。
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
                                                                "direnv" "fzf"
                                                                "starship"
                                                                "zoxide")))
                              `("fish/functions/fenv.main.fish" ,(file-append
                                                                  fish-foreign-env
                                                                  "/share/fish/functions/fenv.main.fish"))
                              `("fish/functions/fenv.fish" ,(file-append
                                                             fish-foreign-env
                                                             "/share/fish/functions/fenv.fish"))))
        ;; 静态包软链指向 /gnu/store 只读副本，运行期改不动源文件；excluded 滤掉临时、VCS、缓存与 fcitx5 运行期产物
        (service home-dotfiles-service-type
                 (home-dotfiles-configuration (directories '("../../dotfiles/immutable"))
                                              (layout 'stow)
                                              (packages '("agents" "desktop"
                                                          "nosdshell" "system"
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
                                                          "\\.mimosa($|/.*)"
                                                          "\\.venv($|/.*)"
                                                          "__pycache__($|/.*)"
                                                          "\\.pyc$"
                                                          "bun\\.lock"
                                                          "fcitx5/conf/cached_layouts"
                                                          "fcitx5/crash\\.log"
                                                          "uv\\.lock"))))))

