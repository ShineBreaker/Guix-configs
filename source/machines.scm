;;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;;
;;; SPDX-License-Identifier: MIT

;; machines.scm — 机器硬件档案库（多机器共存的单一真源）
;;
;; 职责边界：
;;   - 本文件：硬件平台与行为开关（CPU/GPU/微码/散热/电源档位/外设/代理/并行度）
;;   - information.scm：身份与磁盘拓扑（用户名、主机名、LUKS/ESP/swap/Btrfs UUID、
;;     子卷表）。拓扑字段被 tools/rescue-chroot.sh 与 tools/linux-setup 以文本
;;     正则解析，因此必须保持字面 define，不能改为函数求值。
;;
;; 约束：本文件在 (use-modules ...) 之前被 load，必须是纯 Guile——
;; 不得引用任何 (gnu ...) / (guix ...) 绑定。包对象与 local-file 在
;; config.org 中按档案里的名字就地构造。
;;
;; 换机流程：复制一份档案 → 改 id 与字段 → 把 %machine-id 指向新 id。
;; 分步手册见 docs/operations/machine-provision.md。

;;; --- 档案 ---

(define %machine-profiles
  (list
   ;; 当前机器：Redmi Book（Intel Alder Lake，i915 SRIOV，厂商 tuned profile）
   (list
    (cons 'id "redmibook-laptop")
    (cons 'host-name "BrokenShine-Laptop")

    ;; --- CPU / 内核 ---
    (cons 'cpu-vendor 'intel)          ; intel | amd，决定 KVM 参数名与微码来源
    (cons 'cpu-cores 22)               ; --cores=，本机逻辑核数
    (cons 'guix-max-jobs 6)            ; --max-jobs=
    (cons 'microcode 'intel)           ; intel | amd | none，none 时不装 microcode-initrd
    (cons 'kernel-hardware-arguments
          ;; 只放随 CPU/GPU 平台变化的参数；通用参数留在 config.org
          '("kvm_intel.nested=1"
            "kvm_intel.emulate_invalid_guest_state=0"
            "module_blacklist=xe"
            "snd-intel-dspcfg.dsp_driver=3"))
    (cons 'sriov-gpu? #t)              ; #t 时加载 i915-sriov-linux-module

    ;; --- 散热 / 电源 ---
    (cons 'thermald-adaptive? #t)
    (cons 'thermald-ignore-cpuid? #t)
    (cons 'tuned-dir "../source/files/tuned") ; 相对 tmp/，与 tangle 产物的 cwd 一致
    (cons 'tuned-profiles
          '("redmibook-ac"
            "redmibook-ac-performance"
            "redmibook-battery"
            "redmibook-battery-powersave"))
    (cons 'ppd-ac
          '(("power-saver" . "redmibook-battery")
            ("balanced" . "redmibook-ac")
            ("performance" . "redmibook-ac-performance")))
    (cons 'ppd-battery
          '(("power-saver" . "redmibook-battery-powersave")
            ("balanced" . "redmibook-battery")))
    ;; #f = 运行时扫描 /sys/class/power_supply/*/type 为 Mains 的节点；
    ;; 指定字符串则优先按名字读（如新机为 "AC0"）。
    (cons 'ac-supply-name #f)

    ;; --- 外设（udev VID:PID）---
    (cons 'controller-vid "045e")      ; Xbox 手柄
    (cons 'controller-pid "028e")
    (cons 'sayodevice-vid "8089")      ; SayoDevice 客制化键盘
    (cons 'ichip-vid "28e9")           ; iChip 客制化键盘
    (cons 'ichip-pid "31ff")

    ;; --- 网络 ---
    ;; guix-daemon 的 http-proxy。首次装机（age 私钥未就位、mihomo 未起）时
    ;; 必须置 #f，否则 substitute 下载全部失败；密钥就位后翻回字符串并 rebuild。
    (cons 'guix-http-proxy "http://127.0.0.1:7890"))))

;;; --- 选择器 ---

(define %machine-id "redmibook-laptop")

;; 本文件在 use-modules 之前 load，不可用 srfi-1 的 find，手写查找循环。
(define %machine
  (let loop ([left %machine-profiles])
    (cond
     [(null? left)
      (error "machines.scm: 未知的机器档案 id" %machine-id
             "（可选：" (map (lambda (p) (cdr (assq 'id p))) %machine-profiles) "）")]
     [(equal? (cdr (assq 'id (car left))) %machine-id) (car left)]
     [else (loop (cdr left))])))

;;; --- 取值 ---

;; 档案缺字段时返回 default；不传 default 则返回 #f。
(define* (machine-ref key #:optional default)
  (let ([pair (assq key %machine)])
    (if pair (cdr pair) default)))

;; 必填字段：缺失即报错，避免静默拿到 #f 后构建出畸形配置。
(define (machine-required key)
  (let ([value (machine-ref key)])
    (unless value
      (error "machines.scm: 机器档案缺少必填字段" key
             "（档案 id：" %machine-id "）"))
    value))
