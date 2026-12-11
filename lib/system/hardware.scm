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
             (gnu services base)
             (gnu packages guile))

;; 外设节点权限
;; 手柄、背光、cpu_dma_latency、Intel VPU、罗技接收器与客制化键盘的节点权限
(define %system-hardware-services
  (list (udev-rules-service 'android android-udev-rules
                            #:groups '("adbusers"))

        (simple-service 'backlight udev-service-type
                        (list ddcutil light))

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

        ;; WebHID 设备用 hidraw 配 idVendor 覆盖全部分支接口，uaccess 经 udev-acl 给活跃会话下发 ACL，不用 MODE=0666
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

        (udev-rules-service 'solaar
                            (spec->pkg "solaar"))

        (udev-rules-service 'steam-devices steam-devices-udev-rules)
        ;; tuned 来自 jeans 频道，tuned-ppd 承接 powerprofilesctl，与 power-profiles-daemon 同名不可共存
        (service tuned-service-type
                 (tuned-configuration (tuned tuned)
                                      (power-profiles-daemon-support? #t)
                                      (profiles (map (lambda (name)
                                                       (list name
                                                             ;; 动态拼接路径须标记源目录基准，否则 local-file 按 cwd 解析而失败
                                                             (local-file (assume-source-relative-file-name
                                                                          (string-append
                                                                           "../"
                                                                           (machine-required 'tuned-dir)
                                                                           "/"
                                                                           name))
                                                              #:recursive? #t)))
                                                     (machine-required 'tuned-profiles)))
                                      ;; 电池侧三个档位须各配不同 profile，否则 tuned-ppd 抛 Duplicate profile mapping
                                      (ppd-settings (tuned-ppd-settings (profiles
                                                                         (machine-required 'ppd-ac))
                                                                        (battery
                                                                         (machine-required 'ppd-battery))
                                                                        ;; 关闭：监听的 platform_profile 正是 profile 写入目标，会自反馈
                                                                        (sysfs-acpi-monitor?
                                                                         #f)))))
        ;; USB 空闲 600 秒自动挂起；白名单按 VID:PID 设 control=on，规则用 string-append 逐行拼接避免 noweb 缩进
        (udev-rules-service 'usb-autosuspend
                            (file->udev-rule "96-usb-autosuspend.rules"
                                             (plain-file
                                              "96-usb-autosuspend.rules"
                                              (string-append
                                               "# USB runtime PM：空闲 600s 挂起；白名单按 VID:PID 放行（仿下方注释行添加）。\n"
                                               "#ACTION==\"add\", SUBSYSTEM==\"usb\", ATTR{idVendor}==\"28e9\", ATTR{idProduct}==\"31ff\", ATTR{power/control}=\"on\", GOTO=\"usb_pm_end\"\n"
                                               "ACTION==\"add\", SUBSYSTEM==\"usb\", TEST==\"power/control\", ATTR{power/control}=\"auto\", ATTR{power/autosuspend}=\"600\"\n"
                                               "LABEL=\"usb_pm_end\"\n"))))
        (simple-service 'extend-kernel-module-loader
                        kernel-module-loader-service-type

                        '("ip_tables" "iptable_nat"
                          "kvm_intel"
                          "kvmfr"
                          "ntsync"
                          "sch_fq"
                          "tcp_bbr"
                          "uhid"
                          "uinput"
                          "v4l2loopback"
                          "vfio-pci"
                          "zstd"))

        (simple-service 'modprobe-configs etc-service-type
                        (list `("modprobe.d/v4l2loopback.conf" ,(local-file
                                                                 "../../files/rules/v4l2loopback.conf"))
                              `("modprobe.d/kvmfr.conf" ,(plain-file
                                                          "kvmfr.conf"
                                                          "options kvmfr static_size_mb=128\n"))))

        (udev-rules-service 'kvmfr
                            (udev-rule "99-kvmfr.rules"
                                       (string-append
                                        "# Looking Glass 共享内存设备：QEMU 以 nobody:kvm 运行，属组对齐 kvm\n"
                                        "KERNEL==\"kvmfr[0-9]*\", GROUP=\"kvm\", MODE=\"0660\"\n")))

        (simple-service 'zswap-zstd shepherd-root-service-type
                        (list (shepherd-service (provision (list 'zswap-zstd))
                                                (requirement '(kernel-module-loader))
                                                (documentation
                                                 "zstd 模块加载后把 zswap 压缩器切到 zstd。")
                                                (one-shot? #t)
                                                (auto-start? #t)
                                                (respawn? #t)
                                                (start #~(make-forkexec-constructor
                                                          (list #$(file-append
                                                                   guile-3.0
                                                                   "/bin/guile")
                                                           "--no-auto-compile"
                                                           #$(local-file
                                                              "../../files/scripts/zswap-zstd"))
                                                          #:environment-variables
                                                          (environ)
                                                          #:log-file
                                                          "/home/brokenshine/.local/state/shepherd/zswap-zstd.log"))
                                                (stop #~(const #f)))))
        (service kanata-service-type
                 (kanata-configuration (keymaps (list (local-file
                                                       "../../files/rules/kanata-laptop.kbd")))))
        (service bluetooth-service-type
                 (bluetooth-configuration (auto-enable? #t)
                                          (fast-connectable? #t)
                                          (experimental #t)))
        (service earlyoom-service-type
                 (earlyoom-configuration (prefer-regexp
                                          "(zen|firefox|chrom|Web Content|WebExtensions|Isolated|qq|wechat|electron)")
                                         (avoid-regexp
                                          "(shepherd|niri|quickshell|nosd-helpers|pipewire|wireplumber|emacs|dbus|Xwayland|greetd|kdeconnect|earlyoom|guix-daemon|cc1|make|^ld|zstd)")
                                         (run-with-higher-priority? #t)))
        (simple-service 'fingerprint-udev udev-service-type
                        (list libfprint-next))
        (service fprintd-service-type
                 (fprintd-configuration (fprintd fprintd-next)))
        (service opentabletdriver-service-type)
        (service rtkit-service-type)
        (service thermald-service-type
                 (thermald-configuration (adaptive? (machine-required 'thermald-adaptive?))
                                         (ignore-cpuid-check? (machine-required 'thermald-ignore-cpuid?))))))

;; 插拔电源的档位联动
;; udev 插拔电源时插电写 balanced、电池写 power-saver，开机由一次性服务初始化
(define %system-ppd-switch-service
  (let* ([ppdctl (file-append power-profiles-daemon "/bin/powerprofilesctl")]
         ;; performance 不随电源切换（对应 EC FULL_SPEED 风扇全速），需要时手动 powerprofilesctl set performance
         [switch-script (program-file "ppd-profile-switch"
                                      #~(begin
                                          (setenv "PPDCTL"
                                                  #$ppdctl)
                                          (setenv "PPD_AC_SUPPLY_NAME"
                                                  #$(or (machine-ref 'ac-supply-name)
                                                        ""))
                                          (apply execl
                                                 #$(file-append guile-3.0
                                                                "/bin/guile")
                                                 "guile"
                                                 "--no-auto-compile"
                                                 #$(local-file
                                                    "../../files/scripts/ppd-profile-switch")
                                                 (cdr (command-line)))))]
         [rules (file->udev-rule "90-ppd-profile-switch.rules"
                                 (mixed-text-file
                                  "90-ppd-profile-switch.rules"
                                  "ACTION==\"add|change\", SUBSYSTEM==\"power_supply\", "
                                  "ATTR{type}==\"Mains\", ATTR{online}==\"1\", "
                                  "RUN+=\""
                                  switch-script
                                  " on\"\n"
                                  "ACTION==\"add|change\", SUBSYSTEM==\"power_supply\", "
                                  "ATTR{type}==\"Mains\", ATTR{online}==\"0\", "
                                  "RUN+=\""
                                  switch-script
                                  " off\"\n"))])
    ;; 档案给了电源节点名就按名读，为 #f 时扫 /sys/class/power_supply 里 type 为 Mains 的节点
    (list (simple-service 'ppd-profile-init shepherd-root-service-type
                          (list (shepherd-service (provision (list 'ppd-profile-init))
                                                  (requirement '(tuned-ppd
                                                                 user-processes))
                                                  (documentation
                                                   "按当前电源状态初始化 PPD 档位。")
                                                  (one-shot? #t)
                                                  (auto-start? #t)
                                                  (respawn? #t)
                                                  (start #~(make-forkexec-constructor
                                                            (list #$switch-script
                                                                  "init")
                                                            #:environment-variables
                                                            (environ)
                                                            #:log-file
                                                            "/home/brokenshine/.local/state/shepherd/ppd-profile-init.log"))
                                                  (stop #~(const #f)))))
          (udev-rules-service 'ppd-profile-switch rules))))

