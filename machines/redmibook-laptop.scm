;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; machines/redmibook-laptop.scm：本机档案（纯 Guile，在 (use-modules …) 之前 load）。
;; tuned-dir 按仓库根相对书写，hardware.scm 消费时补 ../ 前缀。

;; 本机硬件档案：平台与行为开关（CPU/GPU/微码/散热/电源档位/外设/代理/并行度）。
;; 由 machines.scm 的 %machine-id 选择，换机只改档案与选择器，不动 config.scm；
;; 平台相关内核参数（kvm_intel.*、snd-intel-dspcfg.dsp_driver、module_blacklist=xe）
;; 也从这里读。下面的硬件事实是裁剪清单 files/kernel/redmibook-trim.kconfig 的依据。
(define %machine
  '((id . "redmibook-laptop") (host-name . "BrokenShine-Laptop")
    (cpu-vendor . intel)
    (cpu-cores . 22)
    (guix-max-jobs . 6)
    ;; microcode：微码种类；none 表示这台机不用微码 initrd。initrd 是求值产物，
    ;; 选择分支留在 lib/system/kernel.scm 的 %system-initrd（S5 已裁决例外），
    ;; 换机改这个键时要一并看那段 if。
    (microcode . intel)
    (kernel-hardware-arguments . ("kvm_intel.nested=1"
            "kvm_intel.emulate_invalid_guest_state=0"
            "module_blacklist=xe"
            "snd-intel-dspcfg.dsp_driver=3"))
    (thermald-adaptive? . #t)
    (thermald-ignore-cpuid? . #t)
    (tuned-dir . "../source/files/tuned")
    (tuned-profiles . ("redmibook-ac"
            "redmibook-ac-performance"
            "redmibook-battery"
            "redmibook-battery-powersave"))
    (ppd-ac . (("power-saver" . "redmibook-battery")
            ("balanced" . "redmibook-ac")
            ("performance" . "redmibook-ac-performance")))
    (ppd-battery . (("power-saver" . "redmibook-battery-powersave")
            ("balanced" . "redmibook-battery")))
    (ac-supply-name . #f)
    (controller-vid . "045e")
    (controller-pid . "028e")
    (sayodevice-vid . "8089")
    (ichip-vid . "28e9")
    (ichip-pid . "31ff")
    (guix-http-proxy . "http://127.0.0.1:7890")

    ;; 磁盘拓扑事实。装机（docs/operations/machine-provision.md）、救急
    ;; （tools/rescue-chroot.sh）与核对（tools/provision-check.sh）都按这些值
    ;; 定位设备，改一处即改全部消费点。
    ;; esp-uuid：ESP 的 vfat 短 UUID，本机 /dev/nvme0n1p1。
    (esp-uuid . "9699-52A2")
    ;; swap-uuid：明文 swap 分区 UUID，休眠镜像写在这里，禁 mkswap 与格式化。
    (swap-uuid . "169557cc-00a4-448c-9bb6-7bd80fc2b023")
    ;; btrfs-label：LUKS 内的 Btrfs 卷标，挂载点靠它定位设备。
    (btrfs-label . "Linux")
    ;; btrfs-uuid：LUKS 内 Btrfs 卷 UUID，bees 去重等按 UUID 寻址的消费者共用。
    (btrfs-uuid . "2f6b6499-2a27-4583-847f-dd70b9fcb036")

    ;; 挂载布局：data-root 是本机第二块盘的挂载点（LUKS 内的 DATA/Share 子卷），
    ;; data-dirs 列的目录从它 bind 到 $HOME 下；repo-path 是配置仓库在 data-root
    ;; 里的物理位置，救急脚本进 chroot 后靠它找仓库。换机只改这三个键。
    (data-root . "/data")
    (data-dirs . ("Desktop"
                 "Documents"
                 "Downloads"
                 "Games"
                 "Music"
                 "Pictures"
                 "Programs"
                 "Projects"
                 "Public"
                 "Templates"
                 "Videos"))
    (repo-path . "/data/Projects/dotfiles/guix/Guix-configs")))
