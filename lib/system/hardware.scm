;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/hardware.scm — udev 规则、模块加载与硬件外设服务。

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
             (gnu services pm)
             (gnu services base))

;; 音频中断隔离脚本
;; 扫描 /proc/interrupts，按机器档案将 AudioDSP 绑到独立核并移开 iwlwifi/xhci_hcd 中断。
(define %audio-irq-affinity-script
  (program-file
   "audio-irq-affinity"
   #~(begin
       (use-modules (ice-9 rdelim)
                    (ice-9 regex))
       (define (write-affinity irq value)
         (catch #t
           (lambda ()
             (call-with-output-file
                 (string-append "/proc/irq/" irq "/smp_affinity_list")
               (lambda (port)
                 (display value port))))
           (lambda args #f)))
       (catch #t
         (lambda ()
           (call-with-input-file
               "/proc/interrupts"
             (lambda (port)
               (let loop ([line (read-line port)])
                 (unless (eof-object? line)
                   (let ([match (string-match
                                 "^ *([0-9]+):.* (AudioDSP|iwlwifi[^ ]*|xhci_hcd) *$"
                                 line)])
                     (when match
                       (let ([irq (match:substring match 1)]
                             [name (match:substring match 2)])
                         (write-affinity
                          irq
                          (if (string=? name "AudioDSP")
                              #$(machine-required 'audio-irq-cpu)
                              #$(machine-required 'non-audio-irq-cpus))))))
                   (loop (read-line port)))))))
         (lambda args #f))
       (exit 0))))

;; 外设与电源服务
;; 外设节点权限，tuned 电源档位与蓝牙、指纹、earlyoom、thermald、音频中断隔离服务。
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

        ;; NVMe 调度器固定 none，减少多队列块层额外调度
        (udev-rules-service 'nvme-scheduler
                            (udev-rule "60-nvme-scheduler.rules"
                                       "ACTION==\"add|change\", KERNEL==\"nvme[0-9]*n[0-9]*\", ATTR{queue/scheduler}=\"none\"\n"))

        ;; FlClash TUN 接口创建时根队列切 fq，避免默认队列缓冲膨胀
        (udev-rules-service 'flclash-fq
                            (file->udev-rule
                             "80-flclash-fq.rules"
                             (mixed-text-file
                              "80-flclash-fq.rules"
                              "ACTION==\"add\", SUBSYSTEM==\"net\", KERNEL==\"FlClash\", RUN+=\""
                              (file-append iproute "/sbin/tc")
                              " qdisc replace dev FlClash root fq\"\n")))

        ;; tuned 来自 jeans 频道，tuned-ppd 承接 powerprofilesctl，与 power-profiles-daemon 同名不可共存
        (service tuned-service-type
                 (tuned-configuration (tuned tuned)
                                      (power-profiles-daemon-support? #t)
                                      (profiles (map (lambda (name)
                                                       (list name
                                                             ;; 动态拼接路径须标记源目录基准，否则 local-file 按 cwd 解析而失败
                                                             (local-file (assume-source-relative-file-name
                                                                          (string-append
                                                                           "../../files/tuned/"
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
                          "ntsync"
                          "uhid"
                          "uinput"
                          "v4l2loopback"
                          "vfio-pci"))

        (simple-service 'modprobe-configs etc-service-type
                        (list `("modprobe.d/v4l2loopback.conf" ,(local-file
                                                                 "../../files/rules/v4l2loopback.conf"))
                              `("modprobe.d/iwlmvm.conf" ,(plain-file
                                                           "iwlmvm.conf"
                                                           "options iwlmvm power_scheme=1\n"))))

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
                                          "(shepherd|niri|quickshell|nosd-helpers|pipewire|wireplumber|neomacs|emacs|dbus|Xwayland|greetd|kdeconnect|earlyoom|guix-daemon|cc1|make|^ld|zstd)")
                                         (run-with-higher-priority? #t)))
        (simple-service 'fingerprint-udev udev-service-type
                        (list libfprint-next))
        (service fprintd-service-type
                 (fprintd-configuration (fprintd fprintd-next)))
        (service opentabletdriver-service-type)
        ;; 启动时把 AudioDSP 中断绑到 CPU 10，并将 iwlwifi 与 xhci_hcd 中断移出 CPU 10，失败静默降级不阻塞启动。
        (simple-service 'audio-irq-affinity shepherd-root-service-type
                        (list (shepherd-service (provision (list 'audio-irq-affinity))
                                                (requirement '(udev))
                                                (documentation
                                                 "Pin AudioDSP IRQ to CPU 10 and move WiFi/USB IRQs off it.")
                                                (one-shot? #t)
                                                (respawn? #f)
                                                (start #~(make-forkexec-constructor
                                                          (list #$%audio-irq-affinity-script))))))
        (service thermald-service-type
                 (thermald-configuration (adaptive? (machine-required 'thermald-adaptive?))
                                         (ignore-cpuid-check? (machine-required 'thermald-ignore-cpuid?))))))
