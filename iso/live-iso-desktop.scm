(use-modules (gnu)
             (gnu system)
             (gnu system install)
             (gnu services)
             (gnu services base)
             (gnu services desktop)
             (gnu services networking)
             (gnu services xorg)
             (gnu services dbus)
             (gnu packages shells)
             (gnu packages package-management)
             (gnu packages base)
             (gnu packages linux)
             (gnu packages xfce)
             (gnu services ssh)
             (gnu packages guile)
             (gnu packages texinfo)
             (gnu packages networking)
             (nongnu packages linux)
             (gnu packages gnuzilla)
             (nongnu system linux-initrd)
             (guix channels)
             (guix gexp)
             (guix packages)
             (guix licenses)
             (guix build-system trivial)
             (ice-9 match)
             (srfi srfi-1)
             (srfi srfi-13)
             (srfi srfi-19))

(define %live-base-os
  (make-installation-os))

(define channels-with-nonguix
  (list (channel
         (inherit (car %default-channels))
         (name 'guix)
         (url "https://git.guix.gnu.org/guix.git"))
        (channel
         (name 'nonguix)
         (url "https://gitlab.com/nonguix/nonguix")
         (introduction
          (make-channel-introduction
           "897c1a470da759236cc11798f4e0a5f7d4d59fbc"
           (openpgp-fingerprint
            "2A39 3FFF 68F4 EF7A 3D29  12AF 6F51 20A0 22FB B2D5"))))))

(define live-rescue-tools
  (package
   (name "live-rescue-tools")
   (version "0")
   (source (file-union "rescue-tools"
                       `(("rescue-chroot.sh" ,(local-file "../tools/rescue-chroot.sh"))
                         ("emergency-blue.sh" ,(local-file "../tools/emergency-blue.sh")))))
   (build-system trivial-build-system)
   (arguments
    (list #:builder
          #~(let ([bin (string-append #$output "/bin")])
              (mkdir #$output)
              (mkdir bin)
              (for-each
               (lambda (name)
                 (let ([dst (string-append bin "/" name)])
                   (copy-file (string-append (assoc-ref %build-inputs "source") "/" name) dst)
                   (chmod dst #o555)))
               '("rescue-chroot.sh" "emergency-blue.sh")))))
   (synopsis "Rescue scripts for the live ISO")
   (description "rescue-chroot.sh and emergency-blue.sh on PATH.")
   (home-page "")
   (license expat)))

;; 镜像和 store 可能被他人读取，只带救援说明，不递归收录个人仓库。
(define %live-guides
  (file-union "rescue-guides"
              `(("rescue-chroot.md" ,(local-file "../docs/operations/rescue-chroot.md"))
                ("emergency-blue.md" ,(local-file "../docs/operations/emergency-blue.md")))))

(define %live-users
  (cons* (user-account
          (name "live")
          (group "users")
          ;; 本地 TTY 由安装器自动登录；锁定密码避免默认口令登录。
          (password #f)
          (supplementary-groups '("audio" "video" "netdev"))
          (shell (file-append fish "/bin/fish")))
         (user-account
          (inherit %root-account)
          (password #f)
          (shell (file-append fish "/bin/fish")))
         %base-user-accounts))

(define %live-skeletons
  (append (operating-system-skeletons %live-base-os)
          `(("." ,(local-file "../source/files/livecd" #:recursive? #t))
            ("rescue-guides" ,%live-guides))))

(define %live-cli-packages
  (append (specifications->packages
           '(;; 救援与硬件排障
             "smartmontools"
             "nvme-cli"
             "testdisk"
             "hdparm"
             "efibootmgr"
             "dmidecode"
             "lsof"
             "strace"

             ;; CLI 工具
             "curl"
             "file"
             "fish"
             "git"
             "gnupg"
             "mosh"
             "ncurses"
             "rsync"
             "unzip"

             ;; TUI 安装器依赖
             "guile-newt"
             "guile-parted"

             ;; 网络
             "mihomo"
             "network-manager"
             "bind:utils"

             ;; tangle 依赖
             "emacs-minimal"

             ;; 字体
             "font-sarasa-gothic"))
          (list live-rescue-tools)
          (operating-system-packages %live-base-os)))

(define %live-base-services
  (modify-services (operating-system-user-services %live-base-os)
                   (openssh-service-type
                    config => (openssh-configuration
                               (inherit config)
                               (%auto-start? #f)
                               (permit-root-login #f)
                               (password-authentication? #f)))
                   (guix-service-type
                    config => (guix-configuration (inherit config)
                                                  (channels channels-with-nonguix)))
                   (special-files-service-type
                    files => (append files
                                     `(("/usr/bin/env"
                                        ,(file-append coreutils
                                                      "/bin/env")))))))

(define %xfce-session
  (greetd-user-session
   (command (file-append xfce4-session "/bin/startxfce4"))
   (command-args '("--wayland"))
   (xdg-session-type "wayland")
   (xdg-env? #t)))

(define %live-desktop-os
  (operating-system
   (inherit %live-base-os)
   (timezone "Asia/Shanghai")
   (locale "en_GB.utf8")
   (host-name "live-system")
   (label (format #f "Guix Rescue (~a build)"
                  (date->string (current-date) "~Y-~m-~d")))
   (kernel linux)
   (firmware (cons* linux-firmware
                    (operating-system-firmware %live-base-os)))
   (kernel-arguments '("quiet"))
   (users %live-users)
   (skeletons %live-skeletons)
   (privileged-programs %default-privileged-programs)

   (packages
    (append (specifications->packages
             '(;; 浏览器
               "icecat"
               "icecat-l10n"

               ;; 网络面板
               "network-manager-applet"

               ;; XFCE 套件
               "xfce4-terminal"
               "xfce4-screenshooter"
               "xfce4-taskmanager"
               "thunar"
               "thunar-volman"
               "tumbler"
               "mousepad"
               "ristretto"
               "xfce4-notifyd"
               "xfce4-power-manager"

               ;; Wayland 合成器
               "labwc"
               "wlr-randr"

               ;; 主题
               "adw-gtk3-theme"
               "bibata-cursor-theme"
               "papirus-icon-theme"))
            %live-cli-packages))

   (services
    (append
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
     (list (service elogind-service-type)
           (service xfce-desktop-service-type)
           (service network-manager-service-type)
           (service modem-manager-service-type)
           (service greetd-service-type
                    (greetd-configuration
                     (terminals
                      (list (greetd-terminal-configuration
                             (terminal-vt "7")
                             (terminal-switch #t)
                             (initial-session-user "live")
                             (initial-session-command %xfce-session)
                             (default-session-user "live")
                             (default-session-command %xfce-session)))))))
     (modify-services %live-base-services
                      (delete kmscon-service-type)
                      (delete console-font-service-type)
                      (delete connman-service-type))))))

%live-desktop-os
