;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/home/environment.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu home services)
             (gnu system shadow)
             (guix packages)
             (jeans packages java))

;; 把多版本 OpenJDK（17/21/25）链到 PrismLauncher 的 java 运行时目录，再用
;; home-files-service-type 投放 .guile 与 .Xdefaults 两个基础点文件。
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

;; XDG 变量把配置与数据收进规范目录，持久化边界由 %data-dirs 控制。能接管的
;; 上游目录一律改道（PUB_CACHE、RUSTUP_HOME、IPYTHONDIR、JUPYTER_*、WGETRC 等），
;; 把路径写死 $HOME 且不读环境变量的只能留在原位（.var、.pki、.android 等），迁移
;; 与清理用 tools/xdg-migrate.sh。值里的 $HOME 与 $XDG_* 是 Shell 字面量，Guix 生成
;; setup-environment 时原样保留、登录时再展开；反引号里的 ,(string-append …) 在
;; Guile 求值期拼装，需要 store 路径时改用 gexp 与 file-append。CHROMIUM_FLAGS 当前
;; 没有消费者，Chromium 的 Ozone 参数由包自带 wrapper 传入。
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
