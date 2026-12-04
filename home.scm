;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; home.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

;; %home 的取值；入口 config.scm 在 %system 之前 (load "home.scm")。
;; 本文件不自带导入块：它靠入口的 (use-modules …) 求值，见 plan.md §3.4。

(use-modules (gnu home))

(define %home
  (home-environment
   (packages
    (append %home-desktop-packages
            %home-terminal-packages
            %home-devtools-packages
            %home-user-packages
            %home-custom-packages))
   (services
    (append %home-default-apps-services
            %home-desktop-services
            %home-essential-services
            %home-tool-services
            %home-neomacs-service
            %home-dotfiles-services
            %home-dotfiles-links
            %home-file-extras
            %home-environment-variables
            %home-telemetry-service
            %home-font-services
            %base-home-services))))
