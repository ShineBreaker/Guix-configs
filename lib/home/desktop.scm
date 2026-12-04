;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/home/desktop.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu home services shepherd)
             (gnu home services sound)
             (gnu home services syncthing)
             (gnu packages freedesktop)
             (gnu packages guile)
             (gnu services shepherd)
             (guix gexp)
             (jeans home services desktop)
             (jeans home services hardware)
             (jeans home services tools)
             (jeans packages desktop)
             (nosd home services desktop)
             (rosenthal home services desktop)
             (rosenthal services desktop)
             (gnu packages fcitx5)
             (gnu packages kde-internet)
             (gnu packages linux))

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
