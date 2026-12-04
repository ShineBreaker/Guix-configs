;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; modules/lib/helpers.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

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