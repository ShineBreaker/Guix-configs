;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT

;; home 层装配根：`guix home` 的唯一入口，也是 config.scm 的 home 半边。
;; 自带完整 load 链，因此 `guix home build home.scm -d` 与
;; `guix system build config.scm -d` 里的 home 半边求值相同（同一批 define、
;; 同一顺序）。新增 home 层文件时按下面三段注释归位，不要依赖 config.scm。

(use-modules (gnu home))

;; 机器层：档案与访问器（home 层目前不用机器查询，留着让 home 侧也能查）。
(load "machines.scm")

;; 共享包定义与 home 包集合：blue-fix / steam-fixed 是替换包变量，
;; 只有 %home-custom-packages 消费。
(load "lib/shared/packages.scm")
(load "packages/home-desktop.scm")
(load "packages/home-terminal.scm")
(load "packages/home-devtools.scm")
(load "packages/home-user.scm")
(load "packages/home-custom.scm")

;; home 层：按域分文件，default-apps 最先（它只依赖 guix home services）。
(load "lib/home/default-apps.scm")
(load "lib/home/desktop.scm")
(load "lib/home/services.scm")
(load "lib/home/environment.scm")
(load "lib/home/fonts.scm")
(load "lib/home/dotfiles.scm")

;; 装配：包集合顺序即 profile 顺序，服务集合顺序即 home 代际里的顺序。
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

%home
