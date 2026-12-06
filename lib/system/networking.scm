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
;; 网络栈围绕 nftables 接口信任模型与 age 机密动态注入。三份脚本（mihomo-run、nm-dispatcher-trusted-connection、nftables-reconcile）走同一条渲染流水线：local-file 纳入构建输入（动态拼接路径要包 assume-source-relative-file-name），computed-file 配 substitute* 把 @VAR@ 换成真实路径并赋 0555。占位符按字面名匹配，拼错不会在构建期报错，增改时对照映射表核对。/usr/bin/env 由 special-files-service-type 提供，内核才解析得了带 env -S 的 Guile shebang。
(define %system-networking-services
  (let* ([secret (lambda (name)
                   (local-file (assume-source-relative-file-name (string-append
                                                                  "../../dotfiles/mutable/tools/secrets/.local/share/secrets-encrypted/"
                                                                  name ".age"))))]
         [system-special-files (simple-service 'system-special-files
                                               special-files-service-type
                                               (list (list "/usr/bin/env"
                                                           (file-append
                                                            coreutils
                                                            "/bin/env"))))]
         [age-key (string-append "/home/" username "/.local/share/keys/age")]
         [age-bin (file-append age "/bin/age")]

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

         ;; NM dispatcher：无线接口连上可信 Profile（与 wifi-trust.age 里的
         ;; CONNECTION_ID 精确匹配）时加进 nftables trusted_ifaces，非 up 事件或名单未命中
         ;; 立即移出，只向代理、SSH 等明确端口放行。私钥或密文读不到时按不可信网络处理，
         ;; 不阻断正常联网；日志带 trusted-ssid: 前缀写 stderr。
         [dispatcher-script (render-script "nm-dispatcher-trusted-connection"
                                           (local-file
                                            "../../files/scripts/nm-dispatcher-trusted-connection")
                                           `(("@GUILE_BIN@" . ,(file-append guile-3.0 "/bin/guile"))
                                             ("@AGE_BIN@" . ,age-bin)
                                             ("@AGE_IDENTITY@" . ,age-key)
                                             ("@MKDIR_BIN@" . ,(file-append coreutils "/bin/mkdir"))
                                             ("@NFT_BIN@" . ,(file-append nftables "/sbin/nft"))
                                             ("@TRUSTED_CONNECTIONS_CIPHER@" . ,(secret "wifi-trust"))))]

         ;; 规则集开机整体加载一次，运行期由本 reconciler 在接口 up/down 后恢复动态集合
         ;; 成员（规则文件是 files/rules/nftables.conf）：入站默认 drop，只放行已建立连接、回环、
         ;; DHCP/ICMP 与 Tailscale 端口，virbr0 与 waydroid0 在 forward_ifaces 里转发并为
         ;; virbr0 做 masquerade。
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

         ;; mihomo：解密 mihomo-subscriptions.age，按 KEY="value" 提取订阅（不 eval 解密
         ;; 内容），渲染到 /var/lib/mihomo/config.yaml（mkstemp 原子写、0600）后 execl 拉起。
         ;; 私钥缺失、密文损坏或字段不全即退出，绝不在透明代理失效时静默直连。换订阅执行
         ;; secrets set mihomo-subscriptions MIHOMO_SUB_ONE "<url>"，再 herd restart
         ;; mihomo-daemon。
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

