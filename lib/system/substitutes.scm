;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/substitutes.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu packages package-management)
             (guix gexp)
             (gnu services base))

;; 二进制缓存源
;; 给 guix-daemon 增补二进制缓存源并授信对应 Ed25519 公钥：guix.moe 与 nonguix 代理各带自己的公钥；sjtug 只是官方源的国内反代，复用官方签名，authorized-keys 传空表。Live ISO 复用同一段。
(define %system-substitute-services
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
                            (authorized-keys '())))))

(define (%system-guix-configuration config)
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
