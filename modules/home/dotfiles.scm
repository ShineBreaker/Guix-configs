;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; modules/home/dotfiles.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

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
