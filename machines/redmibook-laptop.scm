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
  '(
   (id . "redmibook-laptop")
   (host-name . "BrokenShine-Laptop")
   (cpu-vendor . intel)
   (cpu-cores . 22)
   (guix-max-jobs . 6)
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
   (guix-http-proxy . "http://127.0.0.1:7890")))
