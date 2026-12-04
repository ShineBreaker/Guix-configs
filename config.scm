(load "source/machines.scm")
(load "source/information.scm")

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

(define %mapped-devices-config
  (list (mapped-device
         (source (uuid %luks-uuid))
         (target %luks-mapper)
         (type luks-device-mapping))))

(define %tmpfs
  (list (file-system
         (mount-point "/")
         (device "tmpfs")
         (type "tmpfs")
         (flags '(no-atime))
         (options "mode=0755,nr_inodes=1m,size=10%")
         (needed-for-boot? #t)
         (check? #f))
        (file-system
         (device "tmpfs")
         (mount-point "/var/lock")
         (type "tmpfs")
         (flags '(no-suid no-dev strict-atime))
         (options "mode=1777,nr_inodes=100k,size=1%")
         (needed-for-boot? #t)
         (create-mount-point? #t)
         (check? #f))))

(define %persist-filesystem
  (map (match-lambda
         ((subvol mount-point)
          (file-system
           (device (file-system-label %btrfs-label))
           (mount-point mount-point)
           (type "btrfs")
           (dependencies %mapped-devices-config)
           (options (string-append "subvol=" subvol "," %btrfs-mount-opts))
           (create-mount-point? #t)
           (needed-for-boot? (not (string=? mount-point "/tmp")))
           (check? (string=? mount-point "/gnu"))))) %btrfs-subvolumes))

(define %data-filesystem
  (file-system
   (device (file-system-label %btrfs-label))
   (mount-point "/data")
   (type "btrfs")
   (dependencies %mapped-devices-config)
   (options (string-append "subvol=" %btrfs-subvol-data "," %btrfs-mount-opts))
   (create-mount-point? #t)))

(define %bind-mounts
  (map (lambda (dirs)
         (file-system
          (mount-point (string-append "/home/" username "/" dirs))
          (device (string-append "/data/" dirs))
          (type "none")
          (flags '(bind-mount))
          (options "x-gvfs-hide")
          (dependencies (list %data-filesystem))
          (create-mount-point? #t))) %data-dirs))

(define %efi-filesystem
  (file-system
   (device (uuid %esp-uuid 'fat))
   (mount-point "/efi")
   (type "vfat")
   (create-mount-point? #t)))

(define %v1-freezer-filesystem
  (file-system
   (device "cgroup")
   (mount-point "/sys/fs/cgroup/freezer")
   (type "cgroup")
   (options "freezer")
   (check? #f)
   (mount-may-fail? #t)
   (shepherd-requirements '(file-system-/sys/fs/cgroup))
   (create-mount-point? #t)))

(define %file-systems-config
  (append %bind-mounts %persist-filesystem %tmpfs
          (list %data-filesystem %efi-filesystem)
          %base-file-systems
          (list %v1-freezer-filesystem)))

(define %swap-devices
  (list (swap-space
         (target (uuid %swap-uuid)))))

(define* (home-daemon-service name command
                              #:key (requirement '())
                              (auto-start? #t) (respawn? #t) (one-shot? #f)
                              (environment-variables #~(environ))
                              (log-file #f)
                              (documentation "[No documentation.]"))
  (shepherd-service
   (provision (list name))
   (requirement requirement)
   (documentation documentation)
   (start #~(lambda args
              ((make-forkexec-constructor
                (list #$@command)
                #:environment-variables #$environment-variables
                #:log-file #$(if log-file
                                 log-file
                                 #~(string-append (or (getenv "XDG_STATE_HOME")
                                                      (string-append (getenv "HOME")
                                                                     "/.local/state"))
                                                  "/shepherd/" #$(symbol->string name)
                                                  ".log")))
               args)))
   (stop #~(make-kill-destructor))
   (auto-start? auto-start?)
   (one-shot? one-shot?)
   (respawn? respawn?)))
(define* (root-daemon-service name command
                              #:key (requirement '())
                              (auto-start? #t) (respawn? #t)
                              one-shot? log-file
                              (documentation "[No documentation.]"))
  (simple-service name shepherd-root-service-type
                  (list (shepherd-service
                         (provision (list name))
                         (requirement requirement)
                         (documentation documentation)
                         (one-shot? one-shot?)
                         (auto-start? auto-start?)
                         (respawn? respawn?)
                         (start #~(make-forkexec-constructor
                                   (list #$@command)
                                   #:log-file #$log-file))
                         (stop #~(make-kill-destructor))))))

(define* (root-one-shot-service name requirement start
                                #:key (stop #~(const #f))
                                (respawn? #t)
                                (modules %default-modules)
                                (documentation "[No documentation.]"))
  (simple-service name shepherd-root-service-type
                  (list (shepherd-service
                         (provision (list name))
                         (requirement requirement)
                         (documentation documentation)
                         (one-shot? #t)
                         (auto-start? #t)
                         (respawn? respawn?)
                         (modules modules)
                         (start start)
                         (stop stop)))))

(load "source/files/kernel/linux-cachyos.scm")
(use-modules ((nongnu packages game-client) #:select (steam)))

(define blue-fix
  (package
   (inherit blue)
   (inputs
    (modify-inputs (package-inputs blue)
                   (replace "guile" guile-3.0-latest)))
   (arguments
    (substitute-keyword-arguments (package-arguments blue)
                                  [(#:tests? orig #t) #f]))))

(define steam-fixed
  (package
   (inherit steam)
   (arguments
    (list
     #:modules '((guix build utils))
     #:builder
     #~(begin
         (use-modules (guix build utils))
         (let* ((out (assoc-ref %outputs "out"))
                (internal-target (string-append (assoc-ref %build-inputs "fhs-internal")
                                                "/sbin/fhs-internal"))
                (internal-dest (string-append out "/sbin/fhs-internal"))
                (manifest-target (assoc-ref %build-inputs "fhs-manifest"))
                (manifest-dest (string-append out "/etc/nonguix-container-manifest.scm"))
                (wrapper-target (assoc-ref %build-inputs "fhs-wrapper"))
                (wrapper-dest (string-append out "/bin/steam")))
           (mkdir-p (string-append out "/sbin"))
           (mkdir-p (string-append out "/etc"))
           (mkdir-p (string-append out "/bin"))
           (symlink internal-target internal-dest)
           (symlink manifest-target manifest-dest)
           (copy-file wrapper-target wrapper-dest)
           (chmod wrapper-dest #o644)
           (substitute* wrapper-dest
                        (("\\(find-files xdg-runtime \"pipewire\"\\)")
                         "(filter (lambda (f) (file-exists? f)) (list (string-append xdg-runtime \"/pipewire-0\") (string-append xdg-runtime \"/pipewire-0.lock\") (string-append xdg-runtime \"/pipewire-0-manager\") (string-append xdg-runtime \"/pipewire-0-manager.lock\")))"))
           (chmod wrapper-dest #o555)
           (symlink (string-append (assoc-ref %build-inputs "wrap-package") "/share")
                    (string-append out "/share"))))))))

(define %home
  (home-environment
   (packages (append
              (specifications->packages
               '(;; 字体
                 "font-awesome"
                 "font-google-noto-emoji"
                 "font-lxgw-neozhisong"
                 "font-maple-font-nf-cn"
              
                 ;; 工具
                 "cliphist"
                 "clipnotify"
                 "dex"
                 "niricapture"
                 "rofi"
                 "solaar"
                 "wl-clipboard"
                 "xclip"
                 "xprop"
                 "xvfb-run"
              
                 ;; 文件管理
                 "disktree-bin"
                 "lxqt-archiver"
                 "lxqt-menu-data"
                 "pcmanfm-qt"
              
                 ;; XDG 相关组件
                 "nosd-helpers"
                 "glib:bin"
                 "oo7"
                 "xdg-desktop-portal-gnome"
                 "xdg-desktop-portal-gtk"
                 "xdg-utils"
              
                 ;; 主题
                 "adw-gtk3-theme"
                 "bibata-cursor-theme"
                 "hicolor-icon-theme"
                 "papirus-icon-theme"
              
                 ;; QT框架相关
                 "qt5ct"
                 "qt6ct"
                 "kvantum"
                 "kvantum-qt5"
                 "qtsvg"))
              (specifications->packages
               '(;; 工具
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
                 "zoxide"))
              (specifications->packages
               '(;; 开发环境
                 "ccls"
                 "clang"
                 "ditaa"
                 "go"
                 "figlet"
                 "graphviz"
                 "jdtls-bin"
                 "jupyter"
                 "node"
                 "openjdk"
                 "plantuml"
                 "python"
                 "rust"
                 "sbcl"
                 "zig"
              
                 ;; LSP & Formatter
                 "biome-bin"
                 "guile-ares-rs"
                 "guile-lsp-server"
                 "gopls"
                 "kotlin-language-server"
                 "lua-language-server"
                 "nixfmt"
                 "node-t1ckbase-vscode-langservers-extracted"
                 "omnisharp"
                 "package-version-server"
                 "python-lsp-black"
                 "rust-analyzer"
                 "shfmt"
                 "typescript-language-server"
                 "yq"
                 "zig-zls"
              
                 ;; 编辑器
                 "openidea-bin"
                 "wu-bin"
              
                 ;; 数据库
                 "dbx-bin"
                 "sqlite"
              
                 ;; 环境管理
                 "bubblewrap"
                 "bun-bin"
                 "direnv"
                 "sdkmanager"
                 "pnpm-bin"
                 "uv"
              
                 ;; 构造工具
                 "gcc-toolchain"
                 "gradle"
                 "make"
                 "node-gyp-build"
                 "pkg-config"
              
                 ;; AI Agent
                 "cindy-cn-bin"
                 "claude-code"
                 "codex-bin"
                 "cua-driver-bin"
                 "magpie-bin"
                 "orca-ide-bin"
                 "pi-bin"
              
                 ;; Android
                 "adb"
                 "fastboot"
              
                 ;; 工具
                 "gh"
                 "guile-json"
                 "jq"
                 "pandoc"
                 "prettier-bin"
                 "reuse"
                 "squashfs-tools"
                 "strace"
                 "texlive-scheme-basic"
                 "xxd"
              
                 ;; 版本管理
                 "gitui"
                 "git-credential-keepassxc"
                 "git-filter-repo"
                 "git-lfs"
              
                 ;; 拼写检查
                 "aspell"
                 "aspell-dict-en"
                 "miscfiles"))
              (specifications->packages
               '(;; 浏览器 & 插件
                 "ungoogled-chromium-wayland"
                 "zen-browser-bin"
              
                 ;; 解码器
                 "gstreamer"
                 "gst-plugins-base"
                 "gst-plugins-good"
                 "gst-plugins-bad"
                 "gst-plugins-ugly"
              
                 ;; 影音
                 "nomacs"
                 "obs"
                 "vlc"
              
                 ;; 生产力工具
                 "filezilla"
                 "keepassxc"
                 "kdeconnect"
                 "officecli-bin"
                 "rayburst-bin"
              
                 ;; 虚拟化
                 "distrobox-se"
                 "freerdp@3"
                 "libguestfs"
                 "libvirt"
                 "looking-glass-client"
                 "podman"
                 "podman-compose"
                 "qemu"
                 "spice"
                 "virt-manager"
                 "waydroid"
                 "waydroid-helper-se"
                 "winapps"
                 "winetricks"
              
                 ;; 娱乐
                 "gamemode"
                 "gamescope"
                 "lzsync"
                 "mangohud"
              
                 "ez2lazer-bin"
                 "g0v0-bin"
                 "osu-lazer-bin"
              
                 "prismlauncher-dolly"
              
                 ;; 命令行工具
                 "age"
                 "agenote"
                 "grim"
                 "mesa-utils"
                 "pinentry-qt"
              
                 ;; TLS 证书
                 "nss-certs"))
              (list blue-fix
                    fprintd-next
                    steam-fixed)))

   (services (append
              (let ((defaults
                      (append-map
                       (match-lambda
                         [(desktop . mimes)
                          (map (lambda (mime) (cons mime desktop)) mimes)])
                       '(("zen.desktop"
                          "x-scheme-handler/http" "x-scheme-handler/https"
                          "x-scheme-handler/about" "x-scheme-handler/chrome"
                          "x-scheme-handler/unknown"
                          "text/html" "application/xhtml+xml")
                         ("pcmanfm-qt.desktop"
                          "inode/directory")
                         ("org.nomacs.ImageLounge.desktop"
                          "image/png" "image/jpeg" "image/gif" "image/webp"
                          "image/bmp" "image/tiff" "image/svg+xml" "image/avif"
                          "image/heif" "image/jxl" "image/vnd.microsoft.icon"
                          "image/x-eps" "image/x-portable-bitmap"
                          "image/x-portable-graymap" "image/x-portable-pixmap")
                         ("vlc.desktop"
                          "video/mp4" "video/webm" "video/mpeg" "video/x-matroska"
                          "application/x-matroska" "audio/x-matroska"
                          "video/vnd.avi" "video/x-flv" "video/quicktime"
                          "video/x-ms-wmv" "application/vnd.ms-asf" "video/mp2t"
                          "video/3gpp" "audio/mpeg" "audio/ogg"
                          "application/ogg" "audio/x-vorbis+ogg"
                          "audio/x-opus+ogg" "audio/opus" "audio/flac"
                          "audio/vnd.wave" "audio/x-wav" "audio/aac"
                          "audio/x-m4a" "audio/x-mpegurl"
                          "application/vnd.apple.mpegurl")
                         ("neomacs.desktop"
                          "text/plain" "text/org" "text/markdown"
                          "text/javascript" "application/javascript"
                          "text/x-scheme" "text/x-emacs-lisp" "text/csv"
                          "text/css" "text/x-nix" "text/x-zig" "text/x-lua"
                          "application/x-gdscript" "application/x-fishscript"
                          "text/x-go" "text/x-cmake" "text/x-patch"
                          "application/x-ipynb+json" "application/json"
                          "application/xml" "application/yaml" "application/toml"
                          "application/x-shellscript" "application/x-desktop"
                          "text/x-csrc" "text/x-chdr" "text/x-c++src"
                          "text/x-c++hdr" "text/x-java" "text/x-python"
                          "text/rust" "application/pdf"
                          "x-scheme-handler/org-protocol")
                         ("org.keepassxc.KeePassXC.desktop"
                          "application/x-keepass2")
                         ("xarchiver.desktop"
                          "application/zip" "application/x-tar"
                          "application/gzip" "application/x-compressed-tar"
                          "application/x-xz" "application/x-xz-compressed-tar"
                          "application/x-bzip" "application/x-bzip2-compressed-tar"
                          "application/zstd" "application/x-zstd-compressed-tar"
                          "application/x-7z-compressed" "application/vnd.rar"
                          "application/x-java-archive")
                         ("org.telegram.desktop.desktop"
                          "x-scheme-handler/tg" "x-scheme-handler/tonsite")
                         ("org.kde.kdeconnect.handler.desktop"
                          "x-scheme-handler/tel" "x-scheme-handler/sms")
                         ("steam.desktop"
                          "x-scheme-handler/steam" "x-scheme-handler/steamlink")
                         ("org.prismlauncher.PrismLauncher.desktop"
                          "x-scheme-handler/curseforge"
                          "x-scheme-handler/prismlauncher"
                          "application/x-modrinth-modpack+zip")
                         ("osu!.desktop"
                          "x-scheme-handler/osu" "application/x-osu-beatmap"
                          "application/x-osu-beatmap-archive"
                          "application/x-osu-skin-archive"
                          "application/x-osu-replay")
                         ("godot.desktop"
                          "application/x-godot-project" "application/x-godot-scene")
                         ("starecho-handler.desktop"
                          "x-scheme-handler/starecho.xutryeditor")
                         ("zcode.desktop"
                          "x-scheme-handler/zcode")))))
              
                (list (simple-service 'default-applications
                                      home-files-service-type
                                      (list (list ".local/share/applications/mimeapps.list"
                                                  (plain-file "mimeapps.list"
                                                              (apply string-append
                                                                     "[Default Applications]\n"
                                                                     (map (lambda (pair)
                                                                            (string-append (car pair) "="
                                                                                           (cdr pair) "\n"))
                                                                          defaults))))))))
              (list (simple-service 'dbus home-shepherd-service-type
                                    (list (shepherd-service
                                           (provision '(dbus))
                                           (start #~(const #t))
                                           (stop #~(const #f)))))
              
                    (service home-fcitx5-service-type
                             (home-fcitx5-configuration (themes (list fcitx5-material-color-theme))
                                                        (input-method-editors (list msime-bin))
                                                        (utilities (list fcitx5-configtool))))
              
                    (service home-graphical-session-service-type
                             (home-graphical-session-configuration
                              (wayland? #t)
                              (x11? #t)))
              
                    (service home-msime-service-type
                             (home-msime-configuration
                              (online? #t)
                              (voice? #f)
                              (clipboard? #t)))
              
                    (service home-nosdshell-service-type)
              
                    (service home-opentabletdriver-service-type)
              
                    (service home-pipewire-service-type)
              
                    (service home-sunshine-service-type)
              
                    (service home-syncthing-service-type))
              (list (simple-service 'essential-desktop-services home-shepherd-service-type
                                    (list
                                     (home-daemon-service 'oo7-daemon
                                                          (list (file-append oo7
                                                                             "/libexec/oo7-daemon"))
                                                          #:requirement '(graphical-session)
                                                          #:one-shot? #t
                                                          #:documentation
                                                          "freedesktop Secret Service 服务端（org.freedesktop.secrets）")
              
                                     (home-daemon-service 'kdeconnect
                                                          (list (file-append kdeconnect
                                                                             "/bin/kdeconnect-indicator"))
                                                          #:requirement '(graphical-session)
                                                          #:auto-start? #f #:respawn? #f)
              
                                     (home-daemon-service 'mpris-proxy
                                                          (list (file-append bluez
                                                                             "/bin/mpris-proxy"))
                                                          #:requirement '(graphical-session))
              
                                     (home-daemon-service 'poweralertd
                                                          (list (file-append poweralertd
                                                                             "/bin/poweralertd")
                                                                "-s")
                                                          #:requirement '(graphical-session))
              
                                     (home-daemon-service 'clipsync
                                                          (list (file-append guile-3.0 "/bin/guile")
                                                                "--no-auto-compile"
                                                                (local-file "tmp/clipsync.scm"))
                                                          #:requirement '(graphical-session)
                                                          #:documentation
                                                          "X11 与 Wayland CLIPBOARD 双向同步"))))
              
              (list (simple-service 'winapps-watchdog-service home-shepherd-service-type
                                    (list
                                     (home-daemon-service 'winapps-watchdog
                                                          (list (file-append guile-3.0
                                                                             "/bin/guile")
                                                                "--no-auto-compile"
                                                                (local-file
                                                                 "dotfiles/immutable/utilities/.local/bin/winapps-watchdog"))
                                                          #:documentation
                                                          "WinApps VM 冻结看门狗：探测 guest 死活，冻结时注入 NMI 触发转储，无效则 system_reset"))))
              (let ([script
                     (program-file
                      "flatpak-profile-install"
                      #~(begin
                          (use-modules (ice-9 rdelim)
                                       (ice-9 popen)
                                       (srfi srfi-1)
                                       (srfi srfi-13))
                          (define flatpak #$(file-append flatpak "/bin/flatpak"))
                          (define apps-file #$(local-file "source/files/flatpak/apps.list"))
                          (define (read-lines path)
                            (call-with-input-file path
                              (lambda (port)
                                (let loop ([acc '()])
                                  (let ([line (read-line port)])
                                    (if (eof-object? line)
                                        (reverse acc)
                                        (loop (cons line acc))))))))
                          (define (run-lines command)
                            (let* ([port (open-input-pipe command)]
                                   [lines (let loop ([acc '()])
                                            (let ([line (read-line port)])
                                              (if (eof-object? line)
                                                  (reverse acc)
                                                  (loop (cons line acc)))))])
                              (close-pipe port)
                              lines))
                          (define wanted
                            (filter (lambda (line)
                                      (and (not (string-null? line))
                                           (not (char=? (string-ref line 0) #\#))))
                                    (map string-trim-both (read-lines apps-file))))
                          (define installed
                            (filter (lambda (line) (not (string-null? line)))
                                    (map string-trim-both
                                         (run-lines
                                          (string-append flatpak " list --app --columns=application")))))
                          (define missing (lset-difference string= wanted installed))
                          ;; 新机首跑时 flathub remote 尚未注册，install 必败；remote-add
                          ;; --if-not-exists 幂等，每次运行前确保 remote 存在。
                          (system* flatpak "remote-add" "--user" "--if-not-exists"
                                   "flathub" "https://dl.flathub.org/repo/flathub.flatpakrepo")
                          (if (null? missing)
                              (begin
                                (format #t "flatpak: 清单内 ~a 个应用已齐~%" (length wanted))
                                (exit 0))
                              (begin
                                (format #t "flatpak: 安装 ~a 个缺失应用：~{~a ~}~%"
                                        (length missing) missing)
                                (exit (if (zero? (apply system* flatpak
                                                        "install" "--user" "-y" "flathub"
                                                        missing))
                                          0
                                          1))))))])
                (list (simple-service 'flatpak-profile-install
                                      home-shepherd-service-type
                                      (list (home-daemon-service
                                             'flatpak-profile-install
                                             (list script)
                                             #:one-shot? #t
                                             #:respawn? #f
                                             #:documentation
                                             "按 source/files/flatpak/apps.list 安装缺失的用户级 flatpak 应用（幂等）。")))))
              (list (simple-service 'adhoc-services home-shepherd-service-type
                                    (list (home-daemon-service
                                           'adhoc-services
                                           (list (file-append guile-3.0 "/bin/guile")
                                                 "--no-auto-compile"
                                                 (local-file
                                                  "dotfiles/mutable/tools/adhoc-services/.local/bin/adhoc-services")
                                                 "reload")
                                           #:requirement '(dbus)
                                           #:one-shot? #t
                                           #:documentation
                                           "扫描 ad-hoc 服务目录并交给 shepherd 管理（一次性触发）"))))
              (list (simple-service 'cpu-dma-latency-service home-shepherd-service-type
                                    (list (home-daemon-service
                                           'cpu-dma-latency
                                           (list
                                            (program-file
                                             "cpu-dma-latency"
                                             #~(begin
                                                 (use-modules (ice-9 binary-ports))
                                                 (let ([port (open-file "/dev/cpu_dma_latency" "wb")])
                                                   (put-bytevector port #vu8(0 0 0 0))
                                                   (force-output port)
                                                   (let loop ()
                                                     (sleep 86400)
                                                     (loop))))))
                                           #:auto-start? #f #:respawn? #f
                                           #:documentation
                                           "Hold /dev/cpu_dma_latency=0 to keep C-states shallow.")
                                          (home-daemon-service
                                           'ac-cpu-dma-policy
                                           (list
                                            (program-file
                                             "ac-cpu-dma-policy"
                                             #~(begin
                                                 (use-modules (ice-9 ftw)
                                                              (ice-9 rdelim))
                                                 (define herd #$(file-append shepherd "/bin/herd"))
                                            
                                                 (define (read-line-if-readable path)
                                                   (false-if-exception
                                                    (call-with-input-file path read-line)))
                                            
                                                 (define (mains-online?)
                                                   (let loop ([devices (or (scandir "/sys/class/power_supply") '())])
                                                     (if (null? devices)
                                                         #f
                                                         (let* ([device (car devices)]
                                                                [base (string-append "/sys/class/power_supply/" device)])
                                                           (if (and (not (member device '("." "..")))
                                                                    (string=? (or (read-line-if-readable
                                                                                   (string-append base "/type")) "")
                                                                              "Mains")
                                                                    (string=? (or (read-line-if-readable
                                                                                   (string-append base "/online")) "")
                                                                              "1"))
                                                               #t
                                                               (loop (cdr devices)))))))
                                            
                                                 (let loop ([state #f])
                                                   (let ([now (mains-online?)])
                                                     (if (eq? now state)
                                                         (begin
                                                           (sleep 5)
                                                           (loop state))
                                                         (let ([action (if now "start" "stop")])
                                                           (if (zero? (system* herd action "cpu-dma-latency"))
                                                               (begin
                                                                 (sleep 5)
                                                                 (loop now))
                                                               (begin
                                                                 (format (current-error-port)
                                                                         "ac-cpu-dma-policy: herd ~a cpu-dma-latency 失败~%"
                                                                         action)
                                                                 (sleep 5)
                                                                 (loop state))))))))))
                                           #:documentation
                                           "Start cpu-dma-latency while external power is connected."))))
              (list (simple-service 'logind-lock-bridge-service home-shepherd-service-type
                                    (list (home-daemon-service
                                           'logind-lock-bridge
                                           (list (file-append guile-3.0 "/bin/guile")
                                                 "--no-auto-compile"
                                                 (local-file "tmp/logind-lock-bridge.scm"))
                                           #:requirement '(graphical-session)
                                           #:documentation
                                           "Bridge logind Lock/PrepareForSleep signals to nosdshell lock."))))
              (let ([flatpak-update
                     (program-file
                      "flatpak-user-update"
                      #~(begin
                          (use-modules (ice-9 ftw)
                                       (ice-9 rdelim)
                                       (srfi srfi-1)
                                       (srfi srfi-13))
                          (define (online? name)
                            (let ([line (false-if-exception
                                         (call-with-input-file
                                             (string-append "/sys/class/power_supply/"
                                                            name "/online")
                                           read-line))])
                              (and line (string=? (string-trim-both line) "1"))))
                          (define (mains-online?)
                            (any (lambda (name)
                                   (and (string-prefix? "A" name)
                                        (online? name)))
                                 (or (scandir "/sys/class/power_supply") '())))
                          (if (not (mains-online?))
                              (exit 0)
                              (exit (if (zero? (system* #$(file-append flatpak "/bin/flatpak")
                                                        "update" "--user" "-y"))
                                        0
                                        1)))))])
                (list (simple-service 'auto-update home-shepherd-service-type
                                      (list
                                       (shepherd-timer '(flatpak-user-update)
                                                       #~(calendar-event #:days-of-week '(saturday)
                                                                         #:hours '(18)
                                                                         #:minutes '(0))
                                                       #~(#$flatpak-update)
                                                       #:requirement '(dbus))))))
              (let ([backup-script
                     (program-file
                      "kb-backup"
                      #~(begin
                          (use-modules (guix build utils)
                                       (ice-9 popen)
                                       (ice-9 rdelim)
                                       (srfi srfi-19))
                          (define home (or (getenv "HOME") "/"))
                          (define repo (string-append home "/Documents/Org"))
                          (define log-path (string-append home "/.cache/kb-backup.log"))
                          (define git #$(file-append git "/bin/git"))
                          ;; 配了远程就推送，本地 git 之外多一份异地副本；未配远程时跳过。
                          (define (has-remote?)
                            (let ([port (open-input-pipe (string-append git " remote"))])
                              (let ([line (read-line port)])
                                (close-pipe port)
                                (not (eof-object? line)))))
                          (define (timestamp)
                            (strftime "%Y-%m-%d %H:%M:%S"
                                      (localtime (time-second (current-time)))))
                          (define (run port . args)
                            (parameterize ((current-output-port port)
                                           (current-error-port port))
                              (apply system* git args)))
                          (mkdir-p (dirname log-path))
                          (let ([port (open-file log-path "a")])
                            (define (warn)
                              (format port "[~a] WARN: Org 知识库备份失败，详见上方 git 输出~%"
                                      (timestamp))
                              (force-output port))
                            (let ([success
                                   (catch #t
                                     (lambda ()
                                       (if (not (file-is-directory? repo))
                                           #f
                                           (let ([old (getcwd)])
                                             (dynamic-wind
                                               (lambda () (chdir repo))
                                               (lambda ()
                                                 (and (zero? (run port "add" "-A"))
                                                      ;; diff --cached --quiet 的退出码语义是
                                                      ;; 「是否有差异」：无改动退 0、有改动退 1。
                                                      ;; 无改动无需 commit 直接成功；有改动才提交。
                                                      ;; 不能用 or 短路——方向会倒挂。
                                                      (if (zero? (run port "diff" "--cached"
                                                                      "--quiet"))
                                                          #t
                                                          (zero? (run port "commit" "-m"
                                                                      (string-append
                                                                       "chore(backup): auto "
                                                                       (timestamp)))))
                                                      ;; 有远程时推送；离线或认证失败会进 WARN，
                                                      ;; 让“备份没推上去”可见而不是静默成功。
                                                      (or (not (has-remote?))
                                                          (zero? (run port "push" "--quiet"))))
                                               (lambda () (chdir old)))))))
                                     (lambda args #f))])
                              (unless success (warn)))
                            (close-port port))
                          (exit 0)))])
                (list (simple-service 'kb-backup home-shepherd-service-type
                                      (list (shepherd-timer '(kb-backup)
                                                            #~(calendar-event #:hours '(22)
                                                                              #:minutes '(0))
                                                            #~(#$backup-script))))))
              (list (service home-neomacs-service-type
                             (home-neomacs-configuration
                              (shepherd-requirement '(graphical-session))
                              (neomacs neomacs-next)
                              (packages (specifications->manifest
                                         '("emacs-expreg"
                                           "emacs-dashboard"
                                           "emacs-nerd-icons"
                                           "emacs-minibuffer-line"
                                           "emacs-indent-bars"
                                           "emacs-goto-chg"
                                           "emacs-nov"
                                           "emacs-multiple-cursors"
                                           "emacs-expand-region"
                                           "emacs-vundo"
                                           "emacs-idle-highlight"
                                           "emacs-tempel"
                                           "emacs-geiser"
                                           "emacs-arei"
                                           "emacs-magit"
                                           "emacs-magit-fast"
                                           "emacs-diff-hl"
                                           "emacs-forge"
                                           "emacs-org-appear"
                                           "emacs-org-modern"
                                           "emacs-org-modern-indent"
                                           "emacs-olivetti"
                                           "emacs-org-roam"
                                           "emacs-emacsql"
                                           "emacs-markdown-mode"
                                           "emacs-apheleia"
                                           "emacs-dape"
                                           "emacs-envrc"
                                           "emacs-rainbow-delimiters"
                                           "emacs-fish-mode"
                                           "emacs-gdscript-mode"
                                           "emacs-kdl-mode"
                                           "emacs-nix-mode"
                                           "emacs-pdf-tools"
                                           "emacs-zig-mode"
                                           "emacs-jupyter"
                                           "emacs-agent-shell"
                                           "emacs-dsh"
                                           "emacs-guix"
                                           "emacs-ghostel"
                                           "emacs-agenote"
                                           "emacs-superchat"
                              
                                           ;; Tree-sitter
                                           "tree-sitter"
                                           "tree-sitter-c"
                                           "tree-sitter-cpp"
                                           "tree-sitter-go"
                                           "tree-sitter-html"
                                           "tree-sitter-java"
                                           "tree-sitter-json"
                                           "tree-sitter-python"
                                           "tree-sitter-rust"
                                           "tree-sitter-typescript"
                                           "tree-sitter-javascript"
                              
                                           ;; 命令行工具
                                           "aspell"
                                           "aspell-dict-en"
                                           "direnv"
                                           "git"
                                           "ripgrep"
                                           "sqlite"
                              
                                           ;; IDE 补全与导航
                                           "emacs-vertico"
                                           "emacs-orderless"
                                           "emacs-marginalia"
                                           "emacs-consult"
                                           "emacs-embark"
                                           "emacs-corfu"
                                           "emacs-cape"
                                           "emacs-kind-icon"
                                           "emacs-eldoc-box"
                                           "emacs-treemacs"
                                           "emacs-treemacs-nerd-icons"
                                           "emacs-colorful-mode"))))))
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
                                                                         "/share/fish/functions/fenv.fish")))))
              (list (service home-dotfiles-service-type
                             (home-dotfiles-configuration
                              (directories '("dotfiles/immutable"))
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
                                          "uv\\.lock"))))
              
                    (simple-service 'prism-jdks home-files-service-type
                                    (map (lambda (jdk)
                                           (list (in-vicinity
                                                  ".local/share/PrismLauncher/java/"
                                                  (package-version jdk)) jdk))
                                         (list temurin17-bin temurin21-bin temurin25-bin))))
              (list (service home-files-service-type
                             `((".guile" ,%default-dotguile)
                               (".Xdefaults" ,%default-xdefaults))))
              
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
                                                            "$XDG_DATA_DIRS")))))
                    (service home-telemetry-service-type))
              (list (simple-service 'extend-fontconfig home-fontconfig-service-type
                                    (list "/run/current-system/profile/share/fonts"
                                          (let ([emoji "Noto Color Emoji"])
                                            `((alias (family "sans-serif")
                                                     (prefer (family ,"Sarasa Gothic SC Nerd Font")
                                                             (family ,emoji)))
                                              (alias (family "serif")
                                                     (prefer (family ,"LXGW Neo ZhiSong")
                                                             (family ,emoji)))
                                              (alias (family "monospace")
                                                     (prefer (family ,"Maple Mono NF CN")
                                                             (family ,"Sarasa Mono SC Nerd Font")
                                                             (family ,emoji))))))))
              %base-home-services))))

(define %system
  (operating-system
   (initrd (if (eq? (machine-ref 'microcode) 'none)
               '()
               microcode-initrd))
   (firmware (list bluez-firmware linux-firmware ovmf-x86-64 sof-firmware))
   (kernel linux-cachyos)
   
   (kernel-arguments
    (append (list (string-append "resume=" %swap-uuid))
            (machine-required 'kernel-hardware-arguments)
            (list "kvm.ignore_msrs=1"
                  "kvm.report_ignored_msrs=0"
                  "loglevel=0"
                  "modprobe.blacklist=wacom,hid_uclogic"
                  "nowatchdog"
                  "preempt=lazy"
                  "quiet"
                  "threadirqs"
                  "zswap.compressor=zstd"
                  "zswap.enabled=1"
                  "zswap.max_pool_percent=35")
            %default-kernel-arguments))
   
   (kernel-loadable-modules (list v4l2loopback-linux-module
                                  kvmfr-linux-module))
   (timezone "Asia/Shanghai")
   (host-name (machine-required 'host-name))
   (locale "zh_CN.utf8")
   (users (cons* (user-account
                  (inherit %root-account)
                  (password #f)
                  (shell (file-append fish "/bin/fish")))
                 (user-account
                  (name username)
                  (group "users")
                  ;; /etc 在 tmpfs 根上，shadow 每次开机重建，#f 即锁定标记；
                  ;; 实际密码由 root-services 的 user-password 服务在每次启动时
                  ;; 从 /var/lib/accounts/<username>.password-hash 注入（fail-closed）。
                  (password #f)
                  (supplementary-groups '("adbusers"
                                          "audio"
                                          "cgroup"
                                          "gamemode"
                                          "input"
                                          "kvm"
                                          "libvirt"
                                          "netdev"
                                          "video"
                                          "wheel"))
                  (shell (file-append fish "/bin/fish")))
                 %base-user-accounts))
   (bootloader (bootloader-configuration
                (bootloader limine-efi-removable-bootloader)
                (targets '("/efi"))))

   (mapped-devices %mapped-devices-config)
   (file-systems %file-systems-config)
   (swap-devices %swap-devices)

   (packages
    (append
     (specifications->packages
      '(;; 系统核心组件
        "cryptsetup"
        "dialog"
        "ncurses"
        "pinentry"
        "rtkit"
     
        ;; 网络与连接
        "bluez"
        "curl"
        "mihomo"
        "netcat-openbsd"
        "wget"
     
        ;; 桌面环境
        "niri"
        "xwayland-satellite"
     
        ;; 桌面服务
        "brightnessctl"
        "libsecret"
        "power-profiles-daemon"
        "poweralertd"
        "trash-cli"
     
        ;; 字体
        "font-sarasa-gothic-nerd-sc"
     
        ;; 命令行
        "kitty"
        "kitty:terminfo"
     
        "fastfetch-minimal"
        "fish"
        "git"
        "ouch"
        "stow"
        "yazi"
     
        ;; 包管理器
        "flatpak"
        "flatpak-xdg-utils"
     
        ;; 工具
        "7zip"
        "gzip"
        "libnotify"
        "ntfs-3g"
        "smartmontools"
        "unrar"
        "unzip"
        "zip"))
     %base-packages))

   (services
    (append
     (map (lambda (tty)
            (service kmscon-service-type
                     (kmscon-configuration (virtual-terminal tty)
                                           (font-engine "pango")
                                           (font-size 24))))
          '("tty2" "tty3" "tty4" "tty5" "tty6"))
     (let ([bees-uuid %btrfs-uuid]
           [user-password-script
            (program-file
             "user-password-apply"
             #~(begin
                 (use-modules (ice-9 popen)
                              (ice-9 rdelim)
                              (srfi srfi-13))
                 (define user #$username)
                 (define hash-file
                   (string-append "/var/lib/accounts/" #$username ".password-hash"))
                 (define chpasswd-bin #$(file-append shadow "/sbin/chpasswd"))
                 (define (log message)
                   (format (current-error-port) "user-password: ~a~%" message))
                 (define (read-hash)
                   (catch #t
                     (lambda ()
                       (let ([line (with-input-from-file hash-file read-line)])
                         (and (string? line) line)))
                     (lambda args #f)))
                 (define (valid-hash? hash)
                   (and (>= (string-length hash) 2)
                        (char=? (string-ref hash 0) #\$)
                        (not (string-index hash #\:))
                        (not (string-index hash #\space))
                        (not (string-index hash (integer->char 9)))))
                 (let ([hash (read-hash)])
                   (cond
                    [(not (file-exists? hash-file))
                     (log (format #f "哈希文件缺失, 账户保持锁定: ~a" hash-file))
                     (exit 1)]
                    [(not (and hash (valid-hash? hash)))
                     (log (format #f "哈希内容非法, 账户保持锁定: ~a" hash-file))
                     (exit 1)]
                    [else
                     (let ([port (open-pipe* OPEN_WRITE chpasswd-bin "-e")])
                       (format port "~a:~a~%" user hash)
                       (force-output port)
                       (let ([status (close-pipe port)])
                         (if (zero? status)
                             (log (format #f "已注入用户 ~a 的密码哈希" user))
                             (begin
                               (log "chpasswd 失败, 账户保持锁定")
                               (exit 1)))))]))))])
       (list (root-one-shot-service 'lock-root-password '(user-processes)
                                    #~(lambda _
                                        ;; /etc 在 tmpfs 根上，shadow 每次开机由 activation 重建，
                                        ;; password #f 直接落为锁定标记；这里再冗余上锁一次。
                                        (unless (zero? (system* #$(file-append shadow "/bin/passwd")
                                                                "--lock" "root"))
                                          (format (current-error-port)
                                                  "lock-root-password: passwd --lock root failed~%"))
                                        #t)
                                    #:documentation "Ensure root password authentication remains locked.")
     
             (root-one-shot-service 'user-password '(user-processes)
                                    #~(lambda _
                                        (zero? (system* #$user-password-script)))
                                    #:documentation "Apply the persistent password hash for the primary user at boot.")
     
             (root-daemon-service 'beesd
                                  (list (program-file
                                         "beesd-run"
                                         (with-imported-modules '((guix build utils))
                                                                #~(begin
                                                                    (use-modules (guix build utils))
                                                                    (let ([link (string-append
                                                                                 "/dev/disk/by-uuid/" #$bees-uuid)])
                                                                      (mkdir-p "/dev/disk/by-uuid")
                                                                      (false-if-exception (delete-file link))
                                                                      (symlink (string-append "/dev/mapper/"
                                                                                              #$%luks-mapper) link)
                                                                      (setenv "PATH"
                                                                              #$(file-append util-linux "/sbin"))
                                                                      (execl #$(file-append (spec->pkg "bees") "/sbin/beesd")
                                                                             "beesd" #$bees-uuid))))))
                                  #:requirement '(file-systems user-processes)
                                  #:log-file "/var/log/beesd.log"
                                  #:documentation "btrfs 去重守护，低频扫描并按负载节流。")
     
             (simple-service 'beesd-conf etc-service-type
                             (list `(,(string-append "bees/" bees-uuid ".conf")
                                     ,(plain-file "bees.conf"
                                                  (string-append
                                                   "UUID=\"" %btrfs-uuid "\"\n"
                                                   "DB_SIZE=$((128*1024*1024))\n"
                                                   "OPTIONS=\"--loadavg-target 5.0 --thread-count 4\"\n")))))
     
             (simple-service 'root-services shepherd-root-service-type
                             (list (shepherd-timer '(fstrim)
                                                   #~(calendar-event
                                                      #:days-of-week '(sunday)
                                                      #:hours '(19)
                                                      #:minutes '(0))
                                                   #~(#$(file-append util-linux
                                                                     "/sbin/fstrim")
                                                        "-av")
                                                   #:requirement '(file-systems))
     
                                   (shepherd-timer '(guix-gc)
                                                   #~(calendar-event
                                                      #:days-of-week '(sunday)
                                                      #:hours '(18)
                                                      #:minutes '(0))
                                                   #~("/run/current-system/profile/bin/guix"
                                                      "gc"
                                                      "-d" "14d"
                                                      "-F" "20G")
                                                   #:requirement '(user-processes
                                                                   guix-daemon))))
     
             (root-daemon-service 'smartd
                                  (list (file-append (spec->pkg "smartmontools") "/sbin/smartd") "-n")
                                  #:requirement '(file-systems)
                                  #:log-file "/var/log/smartd.log"
                                  #:documentation "S.M.A.R.T. 磁盘健康监控守护。")
     
             (simple-service 'smartd-conf etc-service-type
                             (list `("smartd.conf"
                                     ,(local-file "tmp/smartd.conf"))))))
     (list (service nix-ld-service-type
                    (nix-ld-configuration
                     (libraries
                      (append
                       %default-nix-ld-libraries
                       (list
                        ;; 编译工具链
                        gcc-toolchain
     
                        ;; 多媒体与图形
                        ffmpeg
                        gstreamer
                        gst-plugins-base
                        mesa
     
                        ;; 加密与安全
                        gmp
                        libgpg-error
                        nspr
                        (list nss "lib/nss")
                        p11-kit
     
                        ;; 文件系统与压缩
                        e2fsprogs
                        fuse
                        fuse-2
     
                        ;; 桌面与浏览器引擎
                        cups
                        glibc-locales
                        libglvnd
                        libobjc2
                        webkitgtk
                        webkitgtk-for-gtk3
                        webkitgtk-with-libsoup2))))))
     (list (simple-service 'guix-moe-substitutes guix-service-type
                           (guix-extension
                            (substitute-urls '("https://cache-cdn.guix.moe"))
                            (authorized-keys
                             (list (plain-file "guix-moe.pub"
                                               "(public-key (ecc (curve Ed25519) (q #552F670D5005D7EB6ACF05284A1066E52156B51D75DE3EBD3030CD046675D543#)))")))))
     
           (simple-service 'nonguix-substitutes guix-service-type
                           (guix-extension
                            (substitute-urls '("https://nonguix-proxy.ditigal.xyz"))
                            (authorized-keys
                             (list (plain-file "nonguix.pub"
                                               "(public-key (ecc (curve Ed25519) (q #C1FD53E5D4CE971933EC50C9F307AE2171A2D3B52C804642A7A35F84F3A4EA98#)))")))))
     
           (simple-service 'sjtug-substitutes guix-service-type
                           (guix-extension
                            (substitute-urls '("https://mirror.sjtu.edu.cn/guix"
                                               "https://mirrors.sjtug.sjtu.edu.cn/guix-bordeaux"))
                            (authorized-keys '()))))
     (list (udev-rules-service 'android android-udev-rules
                               #:groups '("adbusers"))
     
           (simple-service 'backlight udev-service-type (list ddcutil light))
     
           (udev-rules-service 'controller
                               (udev-rule "60-controller-permission.rules"
                                          (string-append
                                           "KERNEL==\"event*\", ATTRS{idVendor}==\""
                                           (machine-required 'controller-vid)
                                           "\", ATTRS{idProduct}==\""
                                           (machine-required 'controller-pid)
                                           "\", MODE=\"0660\", GROUP=\"users\"")))
     
           (udev-rules-service 'cpu-dma
                               (udev-rule "99-cpu-dma-latency.rules"
                                          "DEVPATH==\"/devices/virtual/misc/cpu_dma_latency\", OWNER=\"root\", GROUP=\"audio\", MODE=\"0660\""))
     
           (udev-rules-service 'intel-vpu
                               (udev-rule "60-intel-vpu.rules"
                                          "SUBSYSTEM==\"accel\", MODE=\"0660\", GROUP=\"video\""))
     
           (udev-rules-service 'sayodevice
                               (udev-rule "60-sayodevice.rules"
                                          (string-append
                                           "KERNEL==\"hidraw*\", ATTRS{idVendor}==\""
                                           (machine-required 'sayodevice-vid)
                                           "\", TAG+=\"uaccess\", TAG+=\"udev-acl\"")))
     
           (udev-rules-service 'ichip-keyboard
                               (udev-rule "60-ichip-keyboard.rules"
                                          (string-append
                                           "KERNEL==\"hidraw*\", ATTRS{idVendor}==\""
                                           (machine-required 'ichip-vid)
                                           "\", ATTRS{idProduct}==\""
                                           (machine-required 'ichip-pid)
                                           "\", TAG+=\"uaccess\", TAG+=\"udev-acl\"")))
     
           (udev-rules-service 'solaar (spec->pkg "solaar"))
     
           (udev-rules-service 'steam-devices steam-devices-udev-rules))
     (list
      (service tuned-service-type
               (tuned-configuration
                (tuned tuned)
                (power-profiles-daemon-support? #t)
                (profiles
                 (map (lambda (name)
                        (list name
                              ;; 动态拼接路径必须标记源目录基准，否则 local-file
                              ;; 退化为按 cwd 解析（仓库根运行时拼出 ../source 的
                              ;; 上一级，canonicalize-path 失败）。
                              (local-file (assume-source-relative-file-name
                                           (string-append "tmp/" (machine-required 'tuned-dir)
                                                          "/" name))
                                          #:recursive? #t)))
                      (machine-required 'tuned-profiles)))
                (ppd-settings
                 (tuned-ppd-settings
                  (profiles (machine-required 'ppd-ac))
                  (battery (machine-required 'ppd-battery))
                  (sysfs-acpi-monitor? #f))))))
     (let* ([ppdctl (file-append power-profiles-daemon "/bin/powerprofilesctl")]
            [switch-script
             (program-file
              "ppd-profile-switch"
              #~(begin
                  (use-modules (ice-9 ftw))
                  (define (read-value path)
                    (false-if-exception (call-with-input-file path read)))
                  ;; 档案指定了名称就优先按名读；未指定或名字不匹配（换机后常见）
                  ;; 则扫描 type=Mains 节点，避免写死 ADP1 导致永远按电池档启动。
                  (define (ac-supply-online?)
                    (let ([named #$(or (machine-ref 'ac-supply-name) "")])
                      (if (and (not (string=? named ""))
                               (equal? (read-value
                                        (string-append "/sys/class/power_supply/"
                                                       named "/online"))
                                       1))
                          #t
                          (let loop ([left (or (false-if-exception
                                                (scandir "/sys/class/power_supply"))
                                               '())])
                            (cond
                             [(null? left) #f]
                             [else
                              (let ([base (string-append
                                           "/sys/class/power_supply/"
                                           (car left))])
                                (if (and (eq? (read-value (string-append base "/type"))
                                              'Mains)
                                         (equal? (read-value (string-append base "/online"))
                                                 1))
                                    #t
                                    (loop (cdr left))))])))))
                  (let* ([args (command-line)]
                         [mode (if (> (length args) 1) (cadr args) "init")]
                         [target (cond [(string=? mode "on") "balanced"]
                                       [(string=? mode "off") "power-saver"]
                                       [else (if (ac-supply-online?)
                                                 "balanced"
                                                 "power-saver")])])
                    (exit (if (zero? (system* #$ppdctl "set" target)) 0 1)))))]
            [rules
             (file->udev-rule
              "90-ppd-profile-switch.rules"
              (mixed-text-file
               "90-ppd-profile-switch.rules"
               "ACTION==\"add|change\", SUBSYSTEM==\"power_supply\", "
               "ATTR{type}==\"Mains\", ATTR{online}==\"1\", "
               "RUN+=\"" switch-script " on\"\n"
               "ACTION==\"add|change\", SUBSYSTEM==\"power_supply\", "
               "ATTR{type}==\"Mains\", ATTR{online}==\"0\", "
               "RUN+=\"" switch-script " off\"\n"))])
       (list
        (root-one-shot-service 'ppd-profile-init
                               '(tuned-ppd user-processes)
                               #~(lambda _
                                   (zero? (system* #$switch-script "init")))
                               #:documentation
                               "按当前电源状态初始化 PPD 档位。")
        (udev-rules-service 'ppd-profile-switch rules)))
     (list (udev-rules-service
            'usb-autosuspend
            (file->udev-rule
             "96-usb-autosuspend.rules"
             (plain-file "96-usb-autosuspend.rules"
                         (string-append
                          "# USB runtime PM：空闲 600s 挂起；白名单按 VID:PID 放行（仿下方注释行添加）。\n"
                          "#ACTION==\"add\", SUBSYSTEM==\"usb\", ATTR{idVendor}==\"28e9\", ATTR{idProduct}==\"31ff\", ATTR{power/control}=\"on\", GOTO=\"usb_pm_end\"\n"
                          "ACTION==\"add\", SUBSYSTEM==\"usb\", TEST==\"power/control\", ATTR{power/control}=\"auto\", ATTR{power/autosuspend}=\"600\"\n"
                          "LABEL=\"usb_pm_end\"\n")))))
     (let* ([secret (lambda (name)
                      (local-file
                       (assume-source-relative-file-name
                        (string-append
                         "dotfiles/mutable/tools/secrets/.local/share/secrets-encrypted/"
                         name ".age"))))]
            [system-special-files
             (simple-service 'system-special-files special-files-service-type
                             (list (list "/usr/bin/env"
                                         (file-append coreutils "/bin/env"))))]
            [age-key (string-append "/home/" username "/.local/share/keys/age")]
            [age-bin (file-append age "/bin/age")]
     
            [render-script
             (lambda (name template pairs)
               (computed-file
                name
                (with-imported-modules
                 '((guix build utils))
                 #~(begin
                     (use-modules (guix build utils))
                     (copy-file #$template #$output)
                     (substitute* #$output
                                  #$@(map (match-lambda
                                            [(pattern . replacement)
                                             (list (list pattern) replacement)])
                                          pairs))
                     (chmod #$output #o555)))))]
     
            [nm-powersave-conf
             (plain-file "wifi-powersave.conf"
                         "[connection]\nwifi.powersave=2\n")]
     
            [dispatcher-script
             (render-script
              "nm-dispatcher-trusted-connection"
              (local-file "tmp/nm-dispatcher-trusted-connection")
              `(("@GUILE_BIN@" . ,(file-append guile-3.0 "/bin/guile"))
                ("@AGE_BIN@" . ,age-bin)
                ("@AGE_IDENTITY@" . ,age-key)
                ("@MKDIR_BIN@" . ,(file-append coreutils "/bin/mkdir"))
                ("@NFT_BIN@" . ,(file-append nftables "/sbin/nft"))
                ("@TRUSTED_CONNECTIONS_CIPHER@" . ,(secret "wifi-trust"))))]
     
            [nft-reconcile-script
             (render-script
              "nftables-reconcile" (local-file "tmp/nftables-reconcile")
              `(("@GUILE_BIN@" . ,(file-append guile-3.0 "/bin/guile"))
                ("@MKDIR_BIN@" . ,(file-append coreutils "/bin/mkdir"))
                ("@NFT_BIN@" . ,(file-append nftables "/sbin/nft"))))]
     
            [mihomo-run-script
             (render-script
              "mihomo-run" (local-file "tmp/mihomo-run")
              `(("@GUILE_BIN@" . ,(file-append guile-3.0 "/bin/guile"))
                ("@AGE_BIN@" . ,age-bin)
                ("@AGE_IDENTITY@" . ,age-key)
                ("@MKDIR_BIN@" . ,(file-append coreutils "/bin/mkdir"))
                ("@MIHOMO_BIN@" . ,(file-append mihomo "/bin/mihomo"))
                ("@MIHOMO_TEMPLATE@"
                 . ,(string-append "/home/" username
                                   "/.config/mihomo/config.yaml"))
                ("@SUBS_CIPHER@" . ,(secret "mihomo-subscriptions"))))])
     
       (list system-special-files
             (root-daemon-service 'nftables-reconciler (list nft-reconcile-script)
                                  #:requirement '(user-processes nftables)
                                  #:log-file "/var/log/nftables-reconciler.log"
                                  #:documentation "Restore dynamic nftables interface memberships.")
     
             (root-daemon-service 'mihomo-daemon (list mihomo-run-script)
                                  #:requirement '(user-processes nftables)
                                  #:log-file "/var/log/mihomo.log"
                                  #:documentation "Run the mihomo daemon.")
     
             (service nftables-service-type
                      (nftables-configuration (ruleset (local-file
                                                        "tmp/nftables.conf"))))
     
             (simple-service 'nm-networkmanager-files activation-service-type
                             (with-imported-modules
                              (source-module-closure '((guix build utils)))
                              #~(begin
                                  (use-modules (guix build utils))
                                  (mkdir-p "/etc/NetworkManager/dispatcher.d")
                                  (mkdir-p "/etc/NetworkManager/conf.d")
                                  (let ([dest "/etc/NetworkManager/dispatcher.d/10-trusted-ssid"])
                                    (copy-file #$dispatcher-script dest)
                                    (chmod dest #o755))
                                  (let ([dest "/etc/NetworkManager/conf.d/wifi-powersave.conf"])
                                    (copy-file #$nm-powersave-conf dest)
                                    (chmod dest #o644))
                                  (false-if-exception
                                   (delete-file
                                    "/etc/NetworkManager/dispatcher.d/20-wifi-powersave")))))
     
             (service openssh-service-type
                      (openssh-configuration
                       (password-authentication? #f)
                       (permit-root-login 'prohibit-password)
                       (x11-forwarding? #f)))
     
             (service tailscale-service-type
                      (tailscale-configuration
                       (verbosity 1)))))
     (list (service dnsmasq-service-type
                    (dnsmasq-configuration (shepherd-provision '(dnsmasq-virbr0))
                                           (extra-options (list
                                                           "--bind-dynamic"
                                                           "--dhcp-range=192.168.10.2,192.168.10.254"
                                                           "--except-interface=lo"
                                                           "--interface=virbr0"))))
     
           (service libvirt-service-type
                    (libvirt-configuration (unix-sock-group "libvirt")))
     
           (service rootless-podman-service-type
                    (rootless-podman-configuration (pam-limits '())
                                                   (subuids (list (subid-range (name
                                                                                username)
                                                                               (start
                                                                                100000)
                                                                               (count
                                                                                65536))))
                                                   (subgids (list (subid-range (name
                                                                                username)
                                                                               (start
                                                                                100000)
                                                                               (count
                                                                                65536))))))
     
           (service static-networking-service-type
                    (list (static-networking (provision '(virbr0-setup))
                                             (links (list (network-link (name
                                                                         "virbr0")
                                                                        (type 'bridge)
                                                                        (arguments '()))))
                                             (addresses (list (network-address (device
                                                                                "virbr0")
                                                                               (value
                                                                                "192.168.10.1/24")))))))
     
           (service virtlog-service-type)
     
           (service waydroid-service-type)
     
           (simple-service 'waydroid-gbinder etc-service-type
                           (list `("gbinder.d/waydroid.conf"
                                   ,(plain-file "waydroid-gbinder.conf"
                                                "[Protocol]
     /dev/binder = aidl2
     /dev/vndbinder = aidl2
     /dev/hwbinder = hidl
     
     [ServiceManager]
     /dev/binder = aidl2
     /dev/vndbinder = aidl2
     /dev/hwbinder = hidl
     "))))
     
           (extra-special-file "/etc/libvirt/qemu.conf"
                               (plain-file "libvirt-qemu.conf"
                                           "cgroup_device_acl = [
       \"/dev/null\", \"/dev/full\", \"/dev/zero\",
       \"/dev/random\", \"/dev/urandom\",
       \"/dev/ptmx\", \"/dev/kvm\", \"/dev/kqemu\",
       \"/dev/rtc\", \"/dev/hpet\", \"/dev/vfio/vfio\",
       \"/dev/net/tun\", \"/dev/net/tap\",
       \"/dev/kvmfr0\"
     ]
     ")))
     (list (simple-service 'extend-kernel-module-loader
                           kernel-module-loader-service-type
     
                           '("ip_tables" "iptable_nat" "kvm_intel" "kvmfr" "ntsync"
                             "sch_fq" "tcp_bbr" "uhid" "uinput" "v4l2loopback"
                             "vfio-pci" "zstd"))
     
           (simple-service 'modprobe-configs etc-service-type
                           (list `("modprobe.d/v4l2loopback.conf"
                                   ,(local-file "tmp/v4l2loopback.conf"))
                                 `("modprobe.d/kvmfr.conf"
                                   ,(plain-file "kvmfr.conf"
                                                "options kvmfr static_size_mb=128\n"))))
     
           (udev-rules-service 'kvmfr
                               (udev-rule
                                "99-kvmfr.rules"
                                (string-append
                                 "# Looking Glass 共享内存设备：QEMU 以 nobody:kvm 运行，属组对齐 kvm\n"
                                 "KERNEL==\"kvmfr[0-9]*\", GROUP=\"kvm\", MODE=\"0660\"\n")))
     
           (root-one-shot-service 'zswap-zstd '(kernel-module-loader)
                                  #~(lambda _
                                      (use-modules (ice-9 textual-ports)
                                                   (srfi srfi-13))
                                      (let ([crypto (false-if-exception
                                                     (call-with-input-file
                                                         "/proc/crypto"
                                                       get-string-all))])
                                        (when (and crypto
                                                   (string-contains crypto "zstd"))
                                          (false-if-exception
                                           (call-with-output-file
                                               "/sys/module/zswap/parameters/compressor"
                                             (lambda (port)
                                               (display "zstd\n" port))))))
                                      #t)
                                  #:modules (cons '(ice-9 textual-ports)
                                                  (cons '(srfi srfi-13)
                                                        %default-modules))
                                  #:documentation
                                  "zstd 模块加载后把 zswap 压缩器切到 zstd。"))
     (list (simple-service 'extend-sysctl sysctl-service-type
                           '(("fs.inotify.max_user_instances" . "1024")
                             ("fs.inotify.max_user_watches" . "524288")
                             ("fs.file-max" . "2097152")
                             ("fs.nr_open" . "2097152")
     
                             ("vm.compaction_proactiveness" . "0")
                             ("vm.dirty_writeback_centisecs" . "1500")
                             ("vm.max_map_count" . "2147483642")
                             ("vm.page-cluster" . "0")
                             ("vm.page_lock_unfairness" . "1")
                             ("vm.stat_interval" . "120")
                             ("vm.vfs_cache_pressure" . "50")
                             ("vm.watermark_scale_factor" . "125")
     
                             ("net.core.default_qdisc" . "fq")
                             ("net.core.netdev_max_backlog" . "5000")
                             ("net.core.rmem_default" . "524288")
                             ("net.core.rmem_max" . "16777216")
                             ("net.core.wmem_default" . "524288")
                             ("net.core.wmem_max" . "16777216")
                             ("net.ipv4.ip_forward" . "1")
                             ("net.ipv4.tcp_congestion_control" . "bbr")
                             ("net.ipv4.tcp_ecn" . "2")
                             ("net.ipv4.tcp_fastopen" . "3")
                             ("net.ipv4.tcp_mtu_probing" . "1")
                             ("net.ipv4.tcp_notsent_lowat" . "16384")
                             ("net.ipv4.tcp_rmem" . "4096 131072 16777216")
                             ("net.ipv4.tcp_wmem" . "4096 65536 16777216")
                             ("net.ipv6.conf.all.forwarding" . "1")
     
                             ("kernel.numa_balancing" . "0")
                             ("kernel.sched_autogroup_enabled" . "1")
                             ("kernel.sysrq" . "1"))))
     (list (service pam-limits-service-type
                    (list (pam-limits-entry "@audio"
                                            'both
                                            'rtprio 90)
                          (pam-limits-entry "@audio"
                                            'both
                                            'memlock
                                            'unlimited)
                          (pam-limits-entry "*"
                                            'both
                                            'nofile 1048576))))
     (list (simple-service 'persistent-machine-id activation-service-type
                           (with-imported-modules
                            (source-module-closure '((guix build utils)))
                            #~(begin
                                (use-modules (guix build utils))
                                (let* ([persistent "/var/lib/dbus/machine-id"]
                                       [etc "/etc/machine-id"]
                                       [uuidgen #$(file-append dbus "/bin/dbus-uuidgen")])
                                  (define (valid-id? file)
                                    ;; 只依赖核心字符端口：恰好 32 个十六进制字符，
                                    ;; 允许末尾一个换行。
                                    (false-if-exception
                                     (call-with-input-file
                                         file
                                       (lambda (port)
                                         (let loop ([index 0])
                                           (let ([char (read-char port)])
                                             (cond
                                              [(= index 32)
                                               (or (eof-object? char)
                                                   (eqv? char #\newline))]
                                              [(not (char? char)) #f]
                                              [(or (char-numeric? char)
                                                   (and (char>=? char #\a)
                                                        (char<=? char #\f)))
                                               (loop (1+ index))]
                                              [else #f])))))))
                                  (mkdir-p "/var/lib/dbus")
                                  (unless (and (file-exists? persistent)
                                               (valid-id? persistent))
                                    (false-if-exception (delete-file persistent))
                                    (invoke uuidgen
                                            (string-append "--ensure=" persistent)))
                                  (false-if-exception (delete-file etc))
                                  (symlink persistent etc))))))
     (list (root-one-shot-service 'cleanup-/tmp '(file-systems)
                                  (with-imported-modules (source-module-closure
                                                          '((guix build utils)))
                                                         #~(lambda ()
                                                             (use-modules (guix build utils))
                                                             (unless (file-exists? "/run/cleanup-tmp-done")
                                                               (false-if-exception
                                                                (invoke #$(file-append findutils "/bin/find")
                                                                        "/tmp" "-mindepth" "1" "-delete"))
                                                               (chmod "/tmp" #o1777)
                                                               (call-with-output-file "/run/cleanup-tmp-done"
                                                                 (lambda (port)
                                                                   (display "done" port))))
                                                             #t))
                                  #:documentation "Empty /tmp once per boot.")
     
           (simple-service 'cleanup-/tmp-prereq user-processes-service-type
                           (list 'cleanup-/tmp)))
     (list (simple-service 'create-xdg-dirs activation-service-type
                           (with-imported-modules
                            (source-module-closure '((guix build utils)))
                            #~(begin
                                (use-modules (guix build utils))
                                (mkdir-p "/data")
                                (chmod "/data" #o755)
                                (let* ([pw (getpwnam #$username)]
                                       [uid (passwd:uid pw)]
                                       [gid (passwd:gid pw)]
                                       [home (string-append "/home/" #$username)])
                                  (for-each
                                   (lambda (dir)
                                     (let ([data-path (string-append "/data/" dir)]
                                           [home-path (string-append home "/" dir)])
                                       (mkdir-p data-path)
                                       (chown data-path uid gid)
                                       (mkdir-p home-path)
                                       (chown home-path uid gid)
                                       (chmod home-path #o755)))
                                   '#$%data-dirs))))))
     (list (root-one-shot-service
            'trash-utab '(file-systems)
            (with-imported-modules (source-module-closure '((guix build utils)))
                                   #~(lambda ()
                                       (let ([home-prefix (string-append "/home/" #$username)]
                                             [entries '()])
                                         (define (source-of fields)
                                           (let loop ([fs (cdr fields)] [idx 1])
                                             (cond [(null? fs) #f]
                                                   [(string=? (car fs) "-")
                                                    (and (>= (length fields) (+ idx 3))
                                                         (list-ref fields (+ idx 2)))]
                                                   [else (loop (cdr fs) (1+ idx))])))
                                         (call-with-input-file "/proc/self/mountinfo"
                                           (lambda (port)
                                             (let loop ()
                                               (let ([line (read-line port)])
                                                 (unless (eof-object? line)
                                                   (let ([fields (string-tokenize line)])
                                                     (when (>= (length fields) 10)
                                                       (let ([id (list-ref fields 0)]
                                                             [root (list-ref fields 3)]
                                                             [target (list-ref fields 4)]
                                                             [source (source-of fields)])
                                                         (when (and source
                                                                    (not (string=? root "/"))
                                                                    (or (string=? target "/data")
                                                                        (string-prefix? home-prefix target)))
                                                           (set! entries
                                                                 (cons (string-append
                                                                        "ID=" id " SRC=" source
                                                                        " TARGET=" target
                                                                        " ROOT=" root
                                                                        " OPTS=x-gvfs-trash")
                                                                       entries))))))
                                                   (loop))))))
                                         (mkdir-p "/run/mount")
                                         (call-with-output-file "/run/mount/utab"
                                           (lambda (port)
                                             (for-each (lambda (entry)
                                                         (display entry port)
                                                         (newline port))
                                                       (reverse entries))))
                                         (chmod "/run/mount/utab" #o644)
                                         #t)))
            #:modules (cons '(ice-9 rdelim) %default-modules)
            #:documentation "Inject x-gvfs-trash into /run/mount/utab for user data mounts."))
     (list (service kanata-service-type
                    (kanata-configuration
                     (keymaps (list (local-file "tmp/kanata-laptop.kbd"))))))
     (append (modify-services %desktop-services
                              (delete console-font-service-type)
                              (elogind-service-type config =>
                                                    (elogind-configuration
                                                     (inherit config)
                                                     (hibernate-mode '(shutdown))
                                                     (handle-lid-switch-external-power 'lock)
                                                     (handle-lid-switch-docked 'ignore)
                                                     (handle-power-key 'lock)
                                                     (handle-suspend-key 'ignore)
                                                     (handle-hibernate-key 'ignore)))
                              (delete gdm-service-type)
                              (guix-service-type config =>
                                                 (guix-configuration (inherit config)
                                                                     (channels guix-channels)
                                                                     (guix (guix-for-channels guix-channels))
                                                                     (extra-options
                                                                      (list (string-append "--cores="
                                                                                           (number->string
                                                                                            (machine-required 'cpu-cores)))
                                                                            (string-append "--max-jobs="
                                                                                           (number->string
                                                                                            (machine-required 'guix-max-jobs)))
                                                                            "--gc-keep-outputs=no"))
                                                                     ;; 首次装机（age 私钥未就位、mihomo 未起）
                                                                     ;; 时档案里置 #f，否则 substitute 全部下载失败。
                                                                     (http-proxy (machine-ref 'guix-http-proxy))
                                                                     (discover? #f)
                                                                     (tmpdir "/var/tmp")))
                              (delete mingetty-service-type)
                              (ntp-service-type config =>
                                                (ntp-configuration
                                                 (inherit config)
                                                 (servers
                                                  (list (ntp-server (type 'pool)
                                                                    (address "cn.pool.ntp.org")
                                                                    (options '("iburst")))
                                                        (ntp-server (type 'server)
                                                                    (address "ntp.aliyun.com")
                                                                    (options '("iburst")))
                                                        (ntp-server (type 'server)
                                                                    (address "ntp.ntsc.ac.cn")
                                                                    (options '("iburst")))))))
                              (delete screen-locker-service-type))
     
             (list
              (simple-service 'block-qq-update hosts-service-type
                              (list (host "127.0.0.1" "qqpatch.gtimg.cn")))
     
              (service bluetooth-service-type
                       (bluetooth-configuration (auto-enable? #t)
                                                (fast-connectable? #t)
                                                (experimental #t)))
     
              (service earlyoom-service-type
                       (earlyoom-configuration
                        (prefer-regexp
                         "(zen|firefox|chrom|Web Content|WebExtensions|Isolated|qq|wechat|electron)")
                        (avoid-regexp
                         "(shepherd|niri|quickshell|nosd-helpers|pipewire|wireplumber|emacs|dbus|Xwayland|greetd|kdeconnect|earlyoom|guix-daemon|cc1|make|^ld|zstd)")
                        (run-with-higher-priority? #t)))
     
              (simple-service 'fingerprint-pam pam-root-service-type
                              (list (pam-extension
                                     (transformer
                                      (lambda (pam)
                                        (let ([fprint-entry
                                               (pam-entry
                                                (control "sufficient")
                                                (module (file-append
                                                         fprintd-next
                                                         "/lib/security/pam_fprintd.so")))])
                                          (if (member (pam-service-name pam)
                                                      '("greetd" "login" "polkit-1"))
                                              (pam-service
                                               (inherit pam)
                                               (auth (cons fprint-entry
                                                           (pam-service-auth pam))))
                                              pam)))))))
     
              (simple-service 'fingerprint-udev udev-service-type
                              (list libfprint-next))
     
              (service fprintd-service-type
                       (fprintd-configuration (fprintd fprintd-next)))
     
              (service gamemode-service-type)
     
              (service gvfs-service-type)
     
              (simple-service 'oo7-pam pam-root-service-type
                              (list (pam-extension
                                     (transformer
                                      (lambda (pam)
                                        (let ([oo7-module (file-append oo7 "/lib/security/pam_oo7.so")])
                                          (cond
                                           ((member (pam-service-name pam) '("greetd" "login"))
                                            (pam-service
                                             (inherit pam)
                                             (auth (append (pam-service-auth pam)
                                                           (list (pam-entry
                                                                  (control "optional")
                                                                  (module oo7-module)))))
                                             (session (append (pam-service-session pam)
                                                              (list (pam-entry
                                                                     (control "optional")
                                                                     (module oo7-module)
                                                                     (arguments '("auto_start"))))))))
                                           ((member (pam-service-name pam) '("passwd"))
                                            (pam-service
                                             (inherit pam)
                                             (password (append (pam-service-password pam)
                                                               (list (pam-entry
                                                                      (control "optional")
                                                                      (module oo7-module)))))))
                                           (else pam))))))))
     
              (service greetd-service-type
                       (greetd-configuration
                        (greeter-supplementary-groups '("video" "audio"))
                        (terminals
                         (list (greetd-terminal-configuration
                                (terminal-vt "7")
                                (terminal-switch #t)
                                (default-session-command
                                  (greetd-tuigreet-session))
                                (initial-session-user username)
                                (initial-session-command "dbus-run-session niri --session"))))))
     
              (simple-service 'hibernate-polkit polkit-service-type
                              (list (file-union
                                     "polkit-hibernate-rules"
                                     `(("share/polkit-1/rules.d/50-hibernate.rules"
                                        ,(local-file "tmp/50-hibernate.rules"))))))
     
              (service mysql-service-type)
     
              (service opentabletdriver-service-type)
     
              (service rtkit-service-type)
     
              (service sunshine-service-type)
     
              ;; thermald 是 Intel 专用服务：换 AMD 机器时档案必须显式声明这两个
              ;; 字段（或整机禁用此服务），用 machine-required 强制档案写清，
              ;; 而不是静默继承 Intel 默认值。
              (service thermald-service-type
                       (thermald-configuration
                        (adaptive? (machine-required 'thermald-adaptive?))
                        (ignore-cpuid-check? (machine-required 'thermald-ignore-cpuid?))))
     
              (simple-service 'udisks-ntfs3 etc-service-type
                              (list `("udisks2/mount_options.conf"
                                      ,(local-file "tmp/mount_options.conf"))))))
     (list (service guix-home-service-type
                    (list (list username %home))))))

   (name-service-switch %mdns-host-lookup-nss)))

%system
