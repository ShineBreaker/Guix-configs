;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/hardware.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu packages freedesktop)
             (gnu services linux)
             (gnu services desktop)
             (gnu services shepherd)
             (guix gexp)
             (jeans packages hardware)
             (jeans services hardware)
             (rosenthal utils packages)
             (gnu packages android)
             (gnu packages games)
             (gnu packages hardware)
             (gnu packages linux)
             (gnu services authentication)
             (gnu services dbus)
             (gnu services pm)
             (gnu services base))

;; 外设节点权限：手柄、背光、cpu_dma_latency、Intel VPU、罗技接收器与客制化键盘。
;; 外设 VID:PID 取自机器档案（controller-* / sayodevice-vid / ichip-*），换外设只
;; 改档案。WebHID 设备用 hidraw 配 ATTRS{idVendor} 一次覆盖键盘下所有分支接口，并
;; 靠 uaccess 与 udev-acl 让 elogind 给活跃会话下发 ACL，不用 MODE=0666 全局暴露。
(define %system-udev-services
  (list (udev-rules-service 'android android-udev-rules
                               #:groups '("adbusers"))
     
           (simple-service 'backlight udev-service-type (list ddcutil light))
     
           (udev-rules-service 'controller
                               (udev-rule "60-controller-permission.rules"
                                          (string-append
                                           "KERNEL==\"event*\", ATTRS{idVendor}==\""
                                           (machine-required 'controller-vid)
                                           "\", ATTRS{idProduct}==\""
                                           (machine-required 'controller-pid)
                                           "\", MODE=\"0660\", GROUP=\"users\"")))
     
           (udev-rules-service 'cpu-dma
                               (udev-rule "99-cpu-dma-latency.rules"
                                          "DEVPATH==\"/devices/virtual/misc/cpu_dma_latency\", OWNER=\"root\", GROUP=\"audio\", MODE=\"0660\""))
     
           (udev-rules-service 'intel-vpu
                               (udev-rule "60-intel-vpu.rules"
                                          "SUBSYSTEM==\"accel\", MODE=\"0660\", GROUP=\"video\""))
     
           (udev-rules-service 'sayodevice
                               (udev-rule "60-sayodevice.rules"
                                          (string-append
                                           "KERNEL==\"hidraw*\", ATTRS{idVendor}==\""
                                           (machine-required 'sayodevice-vid)
                                           "\", TAG+=\"uaccess\", TAG+=\"udev-acl\"")))
     
           (udev-rules-service 'ichip-keyboard
                               (udev-rule "60-ichip-keyboard.rules"
                                          (string-append
                                           "KERNEL==\"hidraw*\", ATTRS{idVendor}==\""
                                           (machine-required 'ichip-vid)
                                           "\", ATTRS{idProduct}==\""
                                           (machine-required 'ichip-pid)
                                           "\", TAG+=\"uaccess\", TAG+=\"udev-acl\"")))
     
           (udev-rules-service 'solaar (spec->pkg "solaar"))
     
           (udev-rules-service 'steam-devices steam-devices-udev-rules)))

;; tuned 来自 jeans 频道（读 /etc/tuned 下的 activation 产物），profile 名单与目录
;; 取自机器档案的 tuned-profiles 与 tuned-dir。tuned-ppd 提供
;; net.hadess.PowerProfiles 承接 powerprofilesctl，与 power-profiles-daemon 的
;; Shepherd provision 同名，二者不可同时启用。电池侧三个 PPD 档位必须各配不同
;; profile，否则 tuned-ppd 启动即抛 Duplicate profile mapping；sysfs-acpi-monitor
;; 关闭，它监听的 platform_profile 正是本机 profile 的写入目标，会自反馈。
(define %system-tuned-service
  (list
      (service tuned-service-type
               (tuned-configuration
                (tuned tuned)
                (power-profiles-daemon-support? #t)
                (profiles
                 (map (lambda (name)
                        (list name
                              ;; 动态拼接路径必须标记源目录基准，否则 local-file
                              ;; 退化为按 cwd 解析（仓库根运行时拼出 ../source 的
                              ;; 上一级，canonicalize-path 失败）。
                              (local-file (assume-source-relative-file-name
                                           (string-append "../" (machine-required 'tuned-dir)
                                                          "/" name))
                                          #:recursive? #t)))
                      (machine-required 'tuned-profiles)))
                (ppd-settings
                 (tuned-ppd-settings
                  (profiles (machine-required 'ppd-ac))
                  (battery (machine-required 'ppd-battery))
                  (sysfs-acpi-monitor? #f)))))))

;; 插拔电源的档位联动走 udev：插电写 balanced、电池写 power-saver，开机由一次性
;; 服务初始化（档案给了电源节点名就按名读，为 #f 时扫 /sys/class/power_supply
;; 里 type 为 Mains 的节点，换机不必改名）。performance 不随电源切换，它对应 EC 的
;; FULL_SPEED、风扇持续全速，需要时用 powerprofilesctl set performance 手动触发。
(define %system-ppd-switch-service
  (let* ([ppdctl (file-append power-profiles-daemon "/bin/powerprofilesctl")]
            [switch-script
             (program-file
              "ppd-profile-switch"
              #~(begin
                  (use-modules (ice-9 ftw))
                  (define (read-value path)
                    (false-if-exception (call-with-input-file path read)))
                  ;; 档案指定了名称就优先按名读；未指定或名字不匹配（换机后常见）
                  ;; 则扫描 type=Mains 节点，避免写死 ADP1 导致永远按电池档启动。
                  (define (ac-supply-online?)
                    (let ([named #$(or (machine-ref 'ac-supply-name) "")])
                      (if (and (not (string=? named ""))
                               (equal? (read-value
                                        (string-append "/sys/class/power_supply/"
                                                       named "/online"))
                                       1))
                          #t
                          (let loop ([left (or (false-if-exception
                                                (scandir "/sys/class/power_supply"))
                                               '())])
                            (cond
                             [(null? left) #f]
                             [else
                              (let ([base (string-append
                                           "/sys/class/power_supply/"
                                           (car left))])
                                (if (and (eq? (read-value (string-append base "/type"))
                                              'Mains)
                                         (equal? (read-value (string-append base "/online"))
                                                 1))
                                    #t
                                    (loop (cdr left))))])))))
                  (let* ([args (command-line)]
                         [mode (if (> (length args) 1) (cadr args) "init")]
                         [target (cond [(string=? mode "on") "balanced"]
                                       [(string=? mode "off") "power-saver"]
                                       [else (if (ac-supply-online?)
                                                 "balanced"
                                                 "power-saver")])])
                    (exit (if (zero? (system* #$ppdctl "set" target)) 0 1)))))]
            [rules
             (file->udev-rule
              "90-ppd-profile-switch.rules"
              (mixed-text-file
               "90-ppd-profile-switch.rules"
               "ACTION==\"add|change\", SUBSYSTEM==\"power_supply\", "
               "ATTR{type}==\"Mains\", ATTR{online}==\"1\", "
               "RUN+=\"" switch-script " on\"\n"
               "ACTION==\"add|change\", SUBSYSTEM==\"power_supply\", "
               "ATTR{type}==\"Mains\", ATTR{online}==\"0\", "
               "RUN+=\"" switch-script " off\"\n"))])
       (list
        (simple-service 'ppd-profile-init shepherd-root-service-type
                        (list (shepherd-service
                               (provision (list 'ppd-profile-init))
                               (requirement '(tuned-ppd user-processes))
                               (documentation "按当前电源状态初始化 PPD 档位。")
                               (one-shot? #t)
                               (auto-start? #t)
                               (respawn? #t)
                               (modules %default-modules)
                               (start #~(lambda _
                                          (zero? (system* #$switch-script "init"))))
                               (stop #~(const #f)))))
        (udev-rules-service 'ppd-profile-switch rules))))

;; USB runtime PM：空闲 600 秒自动挂起，有输入或流量时唤醒；白名单按 VID:PID
;; （查 /sys/bus/usb/devices/*/idVendor 与 idProduct）设 control=on 并跳到
;; usb_pm_end。规则文本用 string-append 逐行拼接，避免 noweb 缩进混进规则文件。
(define %system-usb-autosuspend-udev
  (list (udev-rules-service
            'usb-autosuspend
            (file->udev-rule
             "96-usb-autosuspend.rules"
             (plain-file "96-usb-autosuspend.rules"
                         (string-append
                          "# USB runtime PM：空闲 600s 挂起；白名单按 VID:PID 放行（仿下方注释行添加）。\n"
                          "#ACTION==\"add\", SUBSYSTEM==\"usb\", ATTR{idVendor}==\"28e9\", ATTR{idProduct}==\"31ff\", ATTR{power/control}=\"on\", GOTO=\"usb_pm_end\"\n"
                          "ACTION==\"add\", SUBSYSTEM==\"usb\", TEST==\"power/control\", ATTR{power/control}=\"auto\", ATTR{power/autosuspend}=\"600\"\n"
                          "LABEL=\"usb_pm_end\"\n"))))))

(define %system-kernel-modules-services
  (list (simple-service 'extend-kernel-module-loader
                           kernel-module-loader-service-type
     
                           '("ip_tables" "iptable_nat" "kvm_intel" "kvmfr" "ntsync"
                             "sch_fq" "tcp_bbr" "uhid" "uinput" "v4l2loopback"
                             "vfio-pci" "zstd"))
     
           (simple-service 'modprobe-configs etc-service-type
                           (list `("modprobe.d/v4l2loopback.conf"
                                   ,(local-file "../../tmp/v4l2loopback.conf"))
                                 `("modprobe.d/kvmfr.conf"
                                   ,(plain-file "kvmfr.conf"
                                                "options kvmfr static_size_mb=128\n"))))
     
           (udev-rules-service 'kvmfr
                               (udev-rule
                                "99-kvmfr.rules"
                                (string-append
                                 "# Looking Glass 共享内存设备：QEMU 以 nobody:kvm 运行，属组对齐 kvm\n"
                                 "KERNEL==\"kvmfr[0-9]*\", GROUP=\"kvm\", MODE=\"0660\"\n")))
     
           (simple-service 'zswap-zstd shepherd-root-service-type
                           (list (shepherd-service
                                  (provision (list 'zswap-zstd))
                                  (requirement '(kernel-module-loader))
                                  (documentation "zstd 模块加载后把 zswap 压缩器切到 zstd。")
                                  (one-shot? #t)
                                  (auto-start? #t)
                                  (respawn? #t)
                                  (modules (cons '(ice-9 textual-ports)
                                                 (cons '(srfi srfi-13)
                                                       %default-modules)))
                                  (start #~(lambda _
                                             (use-modules (ice-9 textual-ports)
                                                          (srfi srfi-13))
                                             (let ([crypto (false-if-exception
                                                            (call-with-input-file
                                                                "/proc/crypto"
                                                              get-string-all))])
                                               (when (and crypto
                                                          (string-contains crypto "zstd"))
                                                 (false-if-exception
                                                  (call-with-output-file
                                                      "/sys/module/zswap/parameters/compressor"
                                                    (lambda (port)
                                                      (display "zstd\n" port))))))
                                             #t))
                                  (stop #~(const #f)))))))

(define %system-kanata-service
  (list (service kanata-service-type
                    (kanata-configuration
                     (keymaps (list (local-file "../../tmp/kanata-laptop.kbd")))))))

(define %system-bluetooth-service
  (list (service bluetooth-service-type
                       (bluetooth-configuration (auto-enable? #t)
                                                (fast-connectable? #t)
                                                (experimental #t)))))

(define %system-earlyoom-service
  (list (service earlyoom-service-type
                       (earlyoom-configuration
                        (prefer-regexp
                         "(zen|firefox|chrom|Web Content|WebExtensions|Isolated|qq|wechat|electron)")
                        (avoid-regexp
                         "(shepherd|niri|quickshell|nosd-helpers|pipewire|wireplumber|emacs|dbus|Xwayland|greetd|kdeconnect|earlyoom|guix-daemon|cc1|make|^ld|zstd)")
                        (run-with-higher-priority? #t)))))

(define %system-fingerprint-udev
  (list (simple-service 'fingerprint-udev udev-service-type
                              (list libfprint-next))))

(define %system-fprintd-service
  (list (service fprintd-service-type
                       (fprintd-configuration (fprintd fprintd-next)))))

(define %system-opentabletdriver-service
  (list (service opentabletdriver-service-type)))

(define %system-rtkit-service
  (list (service rtkit-service-type)))

(define %system-thermald-service
  (list (service thermald-service-type
                       (thermald-configuration
                        (adaptive? (machine-required 'thermald-adaptive?))
                        (ignore-cpuid-check? (machine-required 'thermald-ignore-cpuid?))))))
