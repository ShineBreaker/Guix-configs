;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; modules/home/desktop-services.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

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

(define %home-desktop-services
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
              
                    (service home-syncthing-service-type)))

(define %home-essential-services
  (list (simple-service 'essential-desktop-services home-shepherd-service-type
                                    (list
                                     (shepherd-service
                                      (provision (list 'oo7-daemon))
                                      (requirement '(graphical-session))
                                      (documentation "freedesktop Secret Service 服务端（org.freedesktop.secrets）")
                                      (start #~(lambda args
                                                 ((make-forkexec-constructor
                                                   (list #$@(list (file-append oo7
                                                                               "/libexec/oo7-daemon")))
                                                   #:environment-variables #$#~(environ)
                                                   #:log-file #$#~(string-append (or (getenv "XDG_STATE_HOME")
                                                                                   (string-append (getenv "HOME")
                                                                                                  "/.local/state"))
                                                                               "/shepherd/" #$(symbol->string 'oo7-daemon)
                                                                               ".log"))
                                                  args)))
                                      (stop #~(make-kill-destructor))
                                      (auto-start? #t)
                                      (one-shot? #t)
                                      (respawn? #t))
              
                                     (shepherd-service
                                      (provision (list 'kdeconnect))
                                      (requirement '(graphical-session))
                                      (documentation "[No documentation.]")
                                      (start #~(lambda args
                                                 ((make-forkexec-constructor
                                                   (list #$@(list (file-append kdeconnect
                                                                               "/bin/kdeconnect-indicator")))
                                                   #:environment-variables #$#~(environ)
                                                   #:log-file #$#~(string-append (or (getenv "XDG_STATE_HOME")
                                                                                   (string-append (getenv "HOME")
                                                                                                  "/.local/state"))
                                                                               "/shepherd/" #$(symbol->string 'kdeconnect)
                                                                               ".log"))
                                                  args)))
                                      (stop #~(make-kill-destructor))
                                      (auto-start? #f)
                                      (one-shot? #f)
                                      (respawn? #f))
              
                                     (shepherd-service
                                      (provision (list 'mpris-proxy))
                                      (requirement '(graphical-session))
                                      (documentation "[No documentation.]")
                                      (start #~(lambda args
                                                 ((make-forkexec-constructor
                                                   (list #$@(list (file-append bluez
                                                                               "/bin/mpris-proxy")))
                                                   #:environment-variables #$#~(environ)
                                                   #:log-file #$#~(string-append (or (getenv "XDG_STATE_HOME")
                                                                                   (string-append (getenv "HOME")
                                                                                                  "/.local/state"))
                                                                               "/shepherd/" #$(symbol->string 'mpris-proxy)
                                                                               ".log"))
                                                  args)))
                                      (stop #~(make-kill-destructor))
                                      (auto-start? #t)
                                      (one-shot? #f)
                                      (respawn? #t))
              
                                     (shepherd-service
                                      (provision (list 'poweralertd))
                                      (requirement '(graphical-session))
                                      (documentation "[No documentation.]")
                                      (start #~(lambda args
                                                 ((make-forkexec-constructor
                                                   (list #$@(list (file-append poweralertd
                                                                               "/bin/poweralertd")
                                                                  "-s"))
                                                   #:environment-variables #$#~(environ)
                                                   #:log-file #$#~(string-append (or (getenv "XDG_STATE_HOME")
                                                                                   (string-append (getenv "HOME")
                                                                                                  "/.local/state"))
                                                                               "/shepherd/" #$(symbol->string 'poweralertd)
                                                                               ".log"))
                                                  args)))
                                      (stop #~(make-kill-destructor))
                                      (auto-start? #t)
                                      (one-shot? #f)
                                      (respawn? #t))
              
                                     (shepherd-service
                                      (provision (list 'clipsync))
                                      (requirement '(graphical-session))
                                      (documentation "X11 与 Wayland CLIPBOARD 双向同步")
                                      (start #~(lambda args
                                                 ((make-forkexec-constructor
                                                   (list #$@(list (file-append guile-3.0 "/bin/guile")
                                                                  "--no-auto-compile"
                                                                  (local-file "../../tmp/clipsync.scm")))
                                                   #:environment-variables #$#~(environ)
                                                   #:log-file #$#~(string-append (or (getenv "XDG_STATE_HOME")
                                                                                   (string-append (getenv "HOME")
                                                                                                  "/.local/state"))
                                                                               "/shepherd/" #$(symbol->string 'clipsync)
                                                                               ".log"))
                                                  args)))
                                      (stop #~(make-kill-destructor))
                                      (auto-start? #t)
                                      (one-shot? #f)
                                      (respawn? #t))))))
