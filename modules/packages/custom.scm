;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; modules/packages/custom.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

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
(define %home-custom-packages
  (list blue-fix
                    fprintd-next
                    steam-fixed))
