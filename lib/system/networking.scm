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

;; 网络栈
;; 三份脚本经 local-file 与 computed-file 渲染并赋 0555，@VAR@ 占位符拼错不会在构建期报错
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
                                             ("@MKDIR_BIN@" . ,(file-append coreutils "/bin/mkdir"))
                                             ("@NFT_BIN@" . ,(file-append nftables "/sbin/nft"))
                                             ("@TRUSTED_CONNECTIONS_CIPHER@" . ,(secret "wifi-trust"))))]

         ;; 规则集开机整体加载，本 reconciler 在接口 up/down 后恢复动态集合成员
         [nft-reconcile-script (program-file "nftables-reconcile"
                                             #~(begin
                                                 (setenv "NFT_BIN"
                                                         #$(file-append
                                                            nftables
                                                            "/sbin/nft"))
                                                 (setenv "MKDIR_BIN"
                                                         #$(file-append
                                                            coreutils
                                                            "/bin/mkdir"))
                                                 (apply execl
                                                        #$(file-append
                                                           guile-3.0
                                                           "/bin/guile")
                                                        "guile"
                                                        "--no-auto-compile"
                                                        #$(local-file
                                                           "../../files/scripts/nftables-reconcile")
                                                        (cdr (command-line)))))]

         ;; mihomo：解密订阅按 KEY="value" 提取（不 eval），原子写 config.yaml 后 execl，私钥缺失或字段不全即退出，绝不静默直连
         [mihomo-run-script (program-file "mihomo-run"
                                          #~(begin
                                              (setenv "AGE_BIN"
                                                      #$age-bin)
                                              (setenv "AGE_IDENTITY"
                                                      #$age-key)
                                              (setenv "MIHOMO_BIN"
                                                      #$(file-append mihomo
                                                         "/bin/mihomo"))
                                              (setenv "MIHOMO_TEMPLATE"
                                                      #$(string-append
                                                         "/home/" username
                                                         "/.config/mihomo/config.yaml"))
                                              (setenv "SUBS_CIPHER"
                                                      #$(secret
                                                         "mihomo-subscriptions"))
                                              (setenv "MKDIR_BIN"
                                                      #$(file-append coreutils
                                                         "/bin/mkdir"))
                                              (apply execl
                                                     #$(file-append guile-3.0
                                                        "/bin/guile")
                                                     "guile"
                                                     "--no-auto-compile"
                                                     #$(local-file
                                                        "../../files/scripts/mihomo-run")
                                                     (cdr (command-line)))))])
    
    (list system-special-files
          (simple-service 'nftables-reconciler shepherd-root-service-type
                          (list (shepherd-service (provision (list 'nftables-reconciler))
                                                  (requirement '(user-processes
                                                                 nftables))
                                                  (documentation
                                                   "Restore dynamic nftables interface memberships.")
                                                  (one-shot? #f)
                                                  (auto-start? #t)
                                                  (respawn? #t)
                                                  (start #~(make-forkexec-constructor
                                                            (list #$@(list
                                                                      nft-reconcile-script))
                                                            #:log-file
                                                            "/var/log/nftables-reconciler.log"))
                                                  (stop #~(make-kill-destructor)))))

          ;; 换订阅：secrets set mihomo-subscriptions MIHOMO_SUB_ONE "<url>"，再 herd restart mihomo-daemon
          (simple-service 'mihomo-daemon shepherd-root-service-type
                          (list (shepherd-service (provision (list 'mihomo-daemon))
                                                  (requirement '(user-processes
                                                                 nftables))
                                                  (documentation
                                                   "Run the mihomo daemon.")
                                                  (one-shot? #f)
                                                  (auto-start? #t)
                                                  (respawn? #t)
                                                  (start #~(make-forkexec-constructor
                                                            (list #$@(list
                                                                      mihomo-run-script))
                                                            #:log-file
                                                            "/var/log/mihomo.log"))
                                                  (stop #~(make-kill-destructor)))))

          ;; 规则 files/rules/nftables.conf：入站默认 drop，放行已建立连接、回环、DHCP/ICMP 与 Tailscale，virbr0 与 waydroid0 转发
          (service nftables-service-type
                   (nftables-configuration (ruleset (local-file
                                                     "../../files/rules/nftables.conf"))))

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

          (service tailscale-service-type
                   (tailscale-configuration (verbosity 1)))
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
                                                                               "192.168.10.1/24"))))))))))

