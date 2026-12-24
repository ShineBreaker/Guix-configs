;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/networking.scm — 网络服务、防火墙规则集与 NM 可信连接装配。

(use-modules (gnu packages guile)
             (gnu packages gnome)
             (gnu services networking)
             (gnu services shepherd)
             (guix gexp)
             (guix modules)
             (ice-9 match)
             (rosenthal services networking)
             (gnu packages base)
             (gnu packages golang-crypto)
             (gnu packages linux)
             (gnu services dns)
             (gnu services ssh)
             (gnu services base)
             (jeans services networking))

;; 网络栈
;; 脚本经 gexp 注入，@VAR@ 拼错不会在构建期报错
(define %system-networking-services
  (let* ([secret (lambda (name)
                   (local-file (assume-source-relative-file-name (string-append
                                                                  "../../dotfiles/mutable/tools/secrets/.local/share/secrets-encrypted/"
                                                                  name ".age"))))]
         ;; /usr/bin/env 由 special-files-service-type 提供，内核才能解析带 env -S 的 Guile shebang
         [system-special-files (simple-service 'system-special-files
                                               special-files-service-type
                                               (list (list "/usr/bin/env"
                                                           (file-append
                                                            coreutils
                                                            "/bin/env"))))]
         [age-key (string-append "/home/" username "/.local/share/keys/age")]
         [age-bin (file-append age "/bin/age")]

         ;; 动态拼接路径要包 assume-source-relative-file-name，substitute* 按字面名匹配占位符
         [render-script (lambda (name template pairs)
                          (computed-file name
                                         (with-imported-modules '((guix build
                                                                        utils))
                                                                #~(begin
                                                                    (use-modules
                                                                     (guix
                                                                      build
                                                                      utils))
                                                                    (copy-file #$template
                                                                     #$output)
                                                                    (substitute* #$output
                                                                      #$@(map (match-lambda
                                                                                
                                                                                [(pattern . replacement)
                                                                                 (list
                                                                                  (list
                                                                                   pattern)
                                                                                  replacement)])
                                                                          pairs))
                                                                    (chmod #$output
                                                                     #o555)))))]

         [nm-powersave-conf (plain-file "wifi-powersave.conf"
                                        "[connection]\nwifi.powersave=2\n")]

         ;; NM dispatcher：连上 wifi-trust.age 名单内的可信 Profile 才入 trusted_ifaces，其余立即移出，读不到密钥按不可信处理
         [dispatcher-script (render-script "nm-dispatcher-trusted-connection"
                                           (local-file
                                            "../../files/scripts/nm-dispatcher-trusted-connection")
                                           `(("@GUILE_BIN@" . ,(file-append guile-3.0 "/bin/guile"))
                                             ("@AGE_BIN@" . ,age-bin)
                                             ("@AGE_IDENTITY@" . ,age-key)
                                             ("@NFT_BIN@" . ,(file-append nftables "/sbin/nft"))
                                             ("@NMCLI_BIN@" . ,(file-append network-manager "/bin/nmcli"))
                                             ("@TRUSTED_CONNECTIONS_CIPHER@" . ,(secret "wifi-trust"))))])

    (list system-special-files
          (service nftables-service-type
                   (nftables-configuration (ruleset (local-file
                                                     "../../files/rules/nftables.conf"))))
          ;; 事件驱动恢复 trusted_ifaces：无轮询进程，随 nftables/networking 启动与重启同步当前可信 WiFi 接口
          (simple-service 'nftables-trusted-restore shepherd-root-service-type
                          (list (shepherd-service
                                 (provision '(nftables-trusted-restore))
                                 (requirement '(nftables networking))
                                 (documentation "Restore active trusted WiFi interfaces into nftables trusted_ifaces.")
                                 (respawn? #f)
                                 (start #~(lambda _
                                            (system* #$dispatcher-script "--restore")
                                            #t))
                                 (stop #~(const #f)))))

          (simple-service 'nm-networkmanager-files activation-service-type
                          (with-imported-modules (source-module-closure '((guix
                                                                           build
                                                                           utils)))
                                                 #~(begin
                                                     (use-modules (guix build
                                                                        utils))
                                                     (mkdir-p
                                                      "/etc/NetworkManager/dispatcher.d")
                                                     (mkdir-p
                                                      "/etc/NetworkManager/conf.d")
                                                     (let ([dest
                                                            "/etc/NetworkManager/dispatcher.d/10-trusted-ssid"])
                                                       (copy-file #$dispatcher-script
                                                                  dest)
                                                       (chmod dest #o755))
                                                     (let ([dest
                                                            "/etc/NetworkManager/conf.d/wifi-powersave.conf"])
                                                       (copy-file #$nm-powersave-conf
                                                                  dest)
                                                       (chmod dest #o644))
                                                     (false-if-exception (delete-file
                                                                          "/etc/NetworkManager/dispatcher.d/20-wifi-powersave")))))

          (service openssh-service-type
                   (openssh-configuration (password-authentication? #f)
                                          (permit-root-login 'prohibit-password)
                                          (x11-forwarding? #f)))

          (service dnsmasq-service-type
                   (dnsmasq-configuration (shepherd-provision '(dnsmasq-virbr0))
                                          (extra-options (list
                                                          "--bind-dynamic"
                                                          "--dhcp-range=192.168.10.2,192.168.10.254"
                                                          "--except-interface=lo"
                                                          "--interface=virbr0"))))
          (service static-networking-service-type
                   (list (static-networking (provision '(virbr0-setup))
                                            (links (list (network-link (name
                                                                        "virbr0")
                                                                       (type 'bridge)
                                                                       (arguments '
                                                                        ()))))
                                            (addresses (list (network-address (device
                                                                               "virbr0")
                                                                              
                                                                              (value
                                                                               "192.168.10.1/24")))))))
          (service flclash-service-type (flclash-configuration
            (user "brokenshine"))))))

