;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; modules/machines/redmibook-laptop.scm：本机档案（纯 Guile，任何 use-modules 之前 load）。
;; tuned-dir 按 tmp/ 相对书写：旧 tangle（tmp/）直接用，hardware.scm 加 ../ 前缀。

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
