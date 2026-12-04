;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/networking.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu packages guile)
             (gnu services networking)
             (gnu services shepherd)
             (guix gexp)
             (guix modules)
             (ice-9 match)
             (rosenthal packages networking)
             (rosenthal services networking)
             (gnu packages base)
             (gnu packages golang-crypto)
             (gnu packages linux)
             (gnu services dns)
             (gnu services ssh)
             (gnu services base))

(define %system-networking-services
  (let* ([secret (lambda (name)
                      (local-file
                       (assume-source-relative-file-name
                        (string-append
                         "../../dotfiles/mutable/tools/secrets/.local/share/secrets-encrypted/"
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
              (local-file "../../tmp/nm-dispatcher-trusted-connection")
              `(("@GUILE_BIN@" . ,(file-append guile-3.0 "/bin/guile"))
                ("@AGE_BIN@" . ,age-bin)
                ("@AGE_IDENTITY@" . ,age-key)
                ("@MKDIR_BIN@" . ,(file-append coreutils "/bin/mkdir"))
                ("@NFT_BIN@" . ,(file-append nftables "/sbin/nft"))
                ("@TRUSTED_CONNECTIONS_CIPHER@" . ,(secret "wifi-trust"))))]
     
            [nft-reconcile-script
             (render-script
              "nftables-reconcile" (local-file "../../tmp/nftables-reconcile")
              `(("@GUILE_BIN@" . ,(file-append guile-3.0 "/bin/guile"))
                ("@MKDIR_BIN@" . ,(file-append coreutils "/bin/mkdir"))
                ("@NFT_BIN@" . ,(file-append nftables "/sbin/nft"))))]
     
            [mihomo-run-script
             (render-script
              "mihomo-run" (local-file "../../tmp/mihomo-run")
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
             (simple-service 'nftables-reconciler shepherd-root-service-type
                             (list (shepherd-service
                                    (provision (list 'nftables-reconciler))
                                    (requirement '(user-processes nftables))
                                    (documentation "Restore dynamic nftables interface memberships.")
                                    (one-shot? #f)
                                    (auto-start? #t)
                                    (respawn? #t)
                                    (start #~(make-forkexec-constructor
                                              (list #$@(list nft-reconcile-script))
                                              #:log-file "/var/log/nftables-reconciler.log"))
                                    (stop #~(make-kill-destructor)))))
     
             (simple-service 'mihomo-daemon shepherd-root-service-type
                             (list (shepherd-service
                                    (provision (list 'mihomo-daemon))
                                    (requirement '(user-processes nftables))
                                    (documentation "Run the mihomo daemon.")
                                    (one-shot? #f)
                                    (auto-start? #t)
                                    (respawn? #t)
                                    (start #~(make-forkexec-constructor
                                              (list #$@(list mihomo-run-script))
                                              #:log-file "/var/log/mihomo.log"))
                                    (stop #~(make-kill-destructor)))))
     
             (service nftables-service-type
                      (nftables-configuration (ruleset (local-file
                                                        "../../tmp/nftables.conf"))))
     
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
                       (verbosity 1))))))

(define %system-dnsmasq-service
  (list (service dnsmasq-service-type
                    (dnsmasq-configuration (shepherd-provision '(dnsmasq-virbr0))
                                           (extra-options (list
                                                           "--bind-dynamic"
                                                           "--dhcp-range=192.168.10.2,192.168.10.254"
                                                           "--except-interface=lo"
                                                           "--interface=virbr0"))))))

(define %system-static-networking
  (list (service static-networking-service-type
                    (list (static-networking (provision '(virbr0-setup))
                                             (links (list (network-link (name
                                                                         "virbr0")
                                                                        (type 'bridge)
                                                                        (arguments '()))))
                                             (addresses (list (network-address (device
                                                                                "virbr0")
                                                                               (value
                                                                                "192.168.10.1/24")))))))))
