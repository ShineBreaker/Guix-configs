;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; modules/home/environment.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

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

(define %home-file-extras
  (append (list (simple-service 'prism-jdks home-files-service-type
                                    (map (lambda (jdk)
                                           (list (in-vicinity
                                                  ".local/share/PrismLauncher/java/"
                                                  (package-version jdk)) jdk))
                                         (list temurin17-bin temurin21-bin temurin25-bin))))
        (list (service home-files-service-type
                             `((".guile" ,%default-dotguile)
                               (".Xdefaults" ,%default-xdefaults))))))

(define %home-environment-variables
  (list (simple-service 'environment-variables
                                    home-environment-variables-service-type
                                    (append
                                     '(("ANDROID_HOME" . "$HOME/Programs/Android/SDK")
                                       ("BROWSER" . "zen")
                                       ("EDITOR" . "neomacsclient")
                                       ("FREERDP_ASKPASS" . "1")
                                       ("GUIX_PROFILE" . "$HOME/.guix-profile")
                                       ("GUIX_SANDBOX_HOME" . "$XDG_DATA_HOME/Sandbox")
                                       ("LIBVIRT_DEFAULT_URI" . "qemu:///system")
                                       ("QS_ICON_THEME" . "Papirus-Dark")
                                       ("QT_QPA_PLATFORMTHEME" . "qt5ct")
                                     
                                       ("CUA_DRIVER_RS_ENABLE_WAYLAND" . "1")
                                       ("GTK_USE_PORTAL" . "1")
                                       ("_JAVA_AWT_WM_NONREPARENTING" . "1")
                                       ("MOZ_ENABLE_WAYLAND" . "1")
                                       ("NIXOS_OZONE_WL" . "1")
                                       ("QT_AUTO_SCREEN_SCALE_FACTOR" . "1")
                                     
                                       ("XCURSOR_PATH" . "$XCURSOR_PATH:$XDG_DATA_HOME/icons")
                                       ("XCURSOR_SIZE" . "24")
                                       ("XCURSOR_THEME" . "Bibata-Modern-Classic"))
                                     '(("HISTFILE" . "$XDG_STATE_HOME/bash_history")
                                       ("CLAUDE_CONFIG_DIR" . "$XDG_CONFIG_HOME/claude")
                                       ("CODEX_HOME" . "$XDG_CONFIG_HOME/codex")
                                       ("CUA_DRIVER_RS_HOME" . "$XDG_CONFIG_HOME/cua-driver")
                                       ("DOCKER_CONFIG" . "$XDG_CONFIG_HOME/docker")
                                       ("DSH_HOME" . "$XDG_DATA_HOME/dsh")
                                       ("GDBHISTFILE" . "$XDG_STATE_HOME/gdb_history")
                                       ("GNUPGHOME" . "$XDG_DATA_HOME/gnupg")
                                       ("GOMODCACHE" . "$XDG_CACHE_HOME/go/mod")
                                       ("GOPATH" . "$XDG_DATA_HOME/go")
                                       ("GRADLE_USER_HOME" . "$XDG_DATA_HOME/gradle")
                                       ("GUILE_HISTORY" . "$XDG_STATE_HOME/guile_history")
                                       ("IPYTHONDIR" . "$XDG_CONFIG_HOME/ipython")
                                       ("JUPYTER_CONFIG_DIR" . "$XDG_CONFIG_HOME/jupyter")
                                       ("JUPYTER_DATA_DIR" . "$XDG_DATA_HOME/jupyter")
                                       ("JUPYTER_RUNTIME_DIR" . "$XDG_STATE_HOME/jupyter/runtime")
                                       ("MINETEST_USER_PATH" . "$XDG_DATA_HOME/luanti")
                                       ("MYSQL_HISTFILE" . "$XDG_STATE_HOME/mysql_history")
                                       ("NPM_CONFIG_USERCONFIG" . "$XDG_CONFIG_HOME/npm/npmrc")
                                       ("CUDA_CACHE_PATH" . "$XDG_CACHE_HOME/nv")
                                       ("PASEO_HOME" . "$XDG_DATA_HOME/paseo")
                                       ("PASSWORD_STORE_DIR" . "$XDG_DATA_HOME/pass")
                                       ("PI_CODING_AGENT_DIR" . "$XDG_CONFIG_HOME/pi")
                                       ("PI_CODING_AGENT_SESSION_DIR" . "$XDG_STATE_HOME/pi/sessions")
                                       ("PUB_CACHE" . "$XDG_CACHE_HOME/pub")
                                       ("PYTHON_HISTORY" . "$XDG_STATE_HOME/python_history")
                                       ("REASONIX_HOME" . "$XDG_DATA_HOME/reasonix")
                                       ("RUSTUP_HOME" . "$XDG_DATA_HOME/rustup")
                                       ("CARGO_HOME" . "$XDG_DATA_HOME/cargo")
                                       ("SQLITE_HISTORY" . "$XDG_STATE_HOME/sqlite_history")
                                       ("WGETRC" . "$XDG_CONFIG_HOME/wget/wgetrc")
                                       ("WINEPREFIX" . "$XDG_DATA_HOME/wine")
                                       ("ZCODE_PROXY_CONFIG" . "$XDG_CONFIG_HOME/zcode-proxy/config.yaml"))
                                     `(("QT_PLUGIN_PATH" . ,(string-append
                                                             "$HOME/.guix-home/profile/lib/qt5/plugins:"
                                                             "$HOME/.guix-home/profile/lib/qt6/plugins:"
                                                             "/run/current-system/profile/lib/qt5/plugins:"
                                                             "/run/current-system/profile/lib/qt6/plugins"))
                                       ("CHROMIUM_FLAGS" . ,(string-append
                                                             "--enable-features=UseOzonePlatform,WaylandWindowDecorations "
                                                             "--enable-wayland-ime "
                                                             "--ozone-platform-hint=wayland "
                                                             "--wayland-text-input-version=3"))
                                       ("_JAVA_OPTIONS" . ,(string-append
                                                            "-Djava.util.prefs.userRoot=$XDG_CONFIG_HOME/java "
                                                            "-Dawt.toolkit.name=WLToolkit"))
                                       ("XDG_DATA_DIRS" . ,(string-append
                                                            "$XDG_DATA_HOME/flatpak/exports/share:"
                                                            "/var/lib/flatpak/exports/share:"
                                                            "$XDG_DATA_DIRS")))))))
