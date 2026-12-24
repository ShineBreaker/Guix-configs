;;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;;
;;; SPDX-License-Identifier: MIT
;;;
;;; linux-cachyos —— CachyOS 极简白名单内核，定义在本文件，设备资产在 files/kernel/
;;;
;;; 源码用 CachyOS 官方预拼补丁的 tarball（Cachy Sauce + EEVDF），由 nonguix
;;; linux 出构建配方，customize-linux 换源；files/kernel/redmibook-minimal.defconfig
;;; 提供本机正向白名单，通用语义 pin 在本文件，设备 pin 与补丁在设备档案。
;;; BTF 与 sched_ext 需要 Rust 与 Rust binder 工具链，包定义补齐 rust、bindgen 与
;;; rust-src 三个 native input。
;;;
;;; config.scm 唯一加载本文件；三条维护路径：
;;;   升级  只改 %cachyos-version 与 origin 的 base32 两处
;;;   换机  新建 files/kernel/<设备>.scm（导出 %machine-configs）+ 改下方 load 一行
;;;   调优  改 %kernel-common-configs 或设备档案；漂移由构建期 verify-config 点名
;;;
;;; files/kernel/ 下另有 <设备>.scm（设备 pin 与补丁）与 patches/<设备补丁>。

(use-modules (guix download)
             (guix gexp)
             (guix packages)
             (guix utils)
             (nongnu packages linux)
             (gnu packages linux)
             (gnu packages rust)
             (gnu packages rust-apps))

;; 当前设备
;; 换机改这一行；本文件在 lib/shared/，资产在 files/kernel/，故上三级回到仓库根再下探。
(load (string-append (dirname (dirname (dirname (current-filename))))
                     "/files/kernel/redmibook-pro-16-2024.scm"))

;; 内核版本
;; 升级只改 %cachyos-version 与 base32。
(define %cachyos-version
  "7.4.0-1")

;; 内核源码
;; CachyOS 发布 tarball，按 %cachyos-version 拼 URL。
(define %cachyos-origin
  (origin
    (method url-fetch)
    (uri (string-append
          "https://github.com/CachyOS/linux/releases/download/cachyos-"
          %cachyos-version "/cachyos-" %cachyos-version ".tar.gz"))
    ;; 不用 (sha256 …) 兼容写法也不用 (content-hash bv sha256)：两者都靠syntax-case 的 sha256 字面量匹配，而本模块作用域里 (gcrypt hash) 的同名绑定会让匹配失效；字符串单参形式的默认算法经卫生展开引入sha256，不受遮蔽影响
    (hash (content-hash "011wrvb817ylvkx15n5i2gpb9xw5n8xad1rmxzmphykiq2l2vsdp"))))

;; 通用内核档
;; 通用语义 pin 与反选，与设备无关；由 customize-linux 在极简 defconfig 之后覆盖。
(define %kernel-common-configs
  (list
   ;; 子系统门控，sched_ext/BTF/BBR3 依赖
   "CONFIG_NET=y"
   "CONFIG_INET=y"
   "CONFIG_NET_SCHED=y"
   "CONFIG_TCP_CONG_ADVANCED=y"
   "CONFIG_BPF_SYSCALL=y"
   "CONFIG_BPF_JIT=y"
   "CONFIG_DEBUG_KERNEL=y"
   ;; Cachy Sauce 与原生指令集
   "CONFIG_CACHY=y"
   "CONFIG_X86_NATIVE_CPU=y"
   "CONFIG_GENERIC_CPU"
   "CONFIG_MZEN4"
   ;; -O3 编译与 CPU 拓扑收缩
   "CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE_O3=y"
   "CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE"
   "CONFIG_MAXSMP"
   "CONFIG_NR_CPUS=32"
   "CONFIG_NUMA=y"
   "CONFIG_NUMA_BALANCING=y"
   "CONFIG_NUMA_BALANCING_DEFAULT_ENABLED"
   ;; 1000Hz + idle dynticks，关闭全动态 ticks 与 periodic
   "CONFIG_HZ_1000=y"
   "CONFIG_HZ=1000"
   "CONFIG_HZ_250"
   "CONFIG_HZ_300"
   "CONFIG_HZ_PERIODIC"
   "CONFIG_NO_HZ_FULL"
   "CONFIG_NO_HZ_IDLE=y"
   "CONFIG_NO_HZ=y"
   "CONFIG_NO_HZ_COMMON=y"
   ;; 动态抢占，默认 lazy
   "CONFIG_PREEMPT_DYNAMIC=y"
   "CONFIG_PREEMPT_LAZY=y"
   "CONFIG_PREEMPT"
   "CONFIG_PREEMPT_VOLUNTARY"
   "CONFIG_PREEMPT_NONE"
   ;; LRU_GEN 与 madvise THP，配合 zswap
   "CONFIG_LRU_GEN=y"
   "CONFIG_LRU_GEN_ENABLED=y"
   "CONFIG_LRU_GEN_WALKS_MMU=y"
   "CONFIG_TRANSPARENT_HUGEPAGE=y"
   "CONFIG_TRANSPARENT_HUGEPAGE_MADVISE=y"
   "CONFIG_TRANSPARENT_HUGEPAGE_ALWAYS"
   ;; zswap 默认启用并用 zstd 压缩池
   "CONFIG_ZSWAP=y"
   "CONFIG_ZSWAP_DEFAULT_ON=y"
   "CONFIG_ZSWAP_COMPRESSOR_DEFAULT_ZSTD=y"
   "CONFIG_ZSWAP_COMPRESSOR_DEFAULT=\"zstd\""
   "CONFIG_CRYPTO_ZSTD=y"
   ;; BBR3 默认拥塞控制，fq 队列与 cake 模块；CachyOS tcp_bbr3 与 tcp_bbr 共用 tcp_bbr_check_kfunc_ids，内置 BBR3 开 BTF 时须关闭 BBRv1
   "CONFIG_TCP_CONG_BBR"
   "CONFIG_TCP_CONG_BBR3=y"
   "CONFIG_DEFAULT_BBR3=y"
   "CONFIG_DEFAULT_TCP_CONG=\"bbr3\""
   "CONFIG_DEFAULT_CUBIC"
   "CONFIG_NET_SCH_FQ=y"
   "CONFIG_NET_SCH_CAKE=m"
   ;; BTF 与 sched_ext；采用 DWARF4 缩减构建期调试信息体积，REDUCED 与 BTF 互斥
   "CONFIG_DEBUG_INFO_DWARF4=y"
   "CONFIG_DEBUG_INFO_DWARF_TOOLCHAIN_DEFAULT"
   "CONFIG_DEBUG_INFO_DWARF5"
   "CONFIG_DEBUG_INFO_BTF=y"
   "CONFIG_DEBUG_INFO_NONE"
   "CONFIG_DEBUG_INFO_REDUCED"
   "CONFIG_GDB_SCRIPTS"
   "CONFIG_SCHED_CLASS_EXT=y"
   "CONFIG_NET_SCH_BPF=y"
   ;; 必砍死肉：调试、自测、安全与驱动开关统一反选
   "CONFIG_IKHEADERS"
   "CONFIG_DRM_XE"
   "CONFIG_SECURITY_TOMOYO"
   "CONFIG_SECURITY_LOADPIN"
   "CONFIG_STACK_TRACER"
   "CONFIG_HWLAT_TRACER"
   "CONFIG_TIMERLAT_TRACER"
   "CONFIG_OSNOISE_TRACER"
   "CONFIG_FTRACE_SYSCALLS"
   "CONFIG_FUNCTION_ERROR_INJECTION"
   "CONFIG_MEMTEST"
   "CONFIG_X86_DECODER_SELFTEST"
   "CONFIG_EARLY_PRINTK_DBGP"
   "CONFIG_EARLY_PRINTK_USB_XDBC"
   "CONFIG_SCHEDSTATS"
   "CONFIG_SCHED_TRACER"
   ;; 关键启动、中断重映射、加密、控制台与模块解压底线，防止后续精简或升级静默丢失
   "CONFIG_X86_X2APIC=y"
   "CONFIG_IRQ_REMAP=y"
   "CONFIG_INTEL_IOMMU=y"
   "CONFIG_INTEL_IOMMU_DEFAULT_ON"
   "CONFIG_INTEL_IDLE=y"
   "CONFIG_ACPI_DPTF=y"
   "CONFIG_HIDRAW=y"
   "CONFIG_MODULE_DECOMPRESS=y"
   "CONFIG_FONTS=y"
   "CONFIG_FONT_TER16x32=y"
   "CONFIG_FRAMEBUFFER_CONSOLE_DEFERRED_TAKEOVER=y"
   "CONFIG_PRINTK_TIME=y"
   "CONFIG_CRYPTO_XTS=y"
   "CONFIG_CRYPTO_SHA256=y"
   "CONFIG_CRYPTO_SHA512=y"
   "CONFIG_CRYPTO_CRC32C=y"
   "CONFIG_CRYPTO_HMAC=y"
   "CONFIG_CRYPTO_DRBG=y"
   ;; 通用桌面模块需求（防上游 defconfig 漂移）
   "CONFIG_KVM_INTEL=m"
   "CONFIG_NTSYNC=m"
   "CONFIG_INPUT_UINPUT=m"))

;; 内核包
;; customize-linux 用极简 defconfig 与语义 pin，并补齐 Rust Binder 工具链。
(define linux-cachyos
  ;; 极简白名单与语义 pin 由 customize-linux 合并成 guix_defconfig
  (let ([kernel (customize-linux #:name "linux-cachyos"
                                 #:linux linux-7.3
                                 #:source %cachyos-origin
                                 #:defconfig (local-file (string-append (dirname
                                                                         (dirname
                                                                          (dirname
                                                                           (current-filename))))
                                                                         "/files/kernel/redmibook-minimal.defconfig"))
                                 #:configs (append %kernel-common-configs
                                                   %machine-configs))])
    (package
      (inherit kernel)
      (version %cachyos-version)
      ;; 设备补丁叠加在源本身上，换机时由设备档案提供
      (source
       (origin
         (inherit (package-source kernel))
         (patches %machine-patches)))
      ;; Rust Binder 与 BTF 需要 rustc、bindgen 与 rust-src 输出
      (native-inputs
       (append (package-native-inputs kernel)
               (list (list "rust" rust)
                     (list "rust-bindgen" rust-bindgen-cli)
                     (list "rust-src" rust "rust-src"))))
      ;; configure 前定位 rust-src 输出，供 Kconfig 与 rust/Makefile 使用
      (arguments
       (substitute-keyword-arguments (package-arguments kernel)
         ((#:phases phases)
          #~(modify-phases #$phases
              (add-before 'configure 'set-rust-env
                (lambda* (#:key inputs #:allow-other-keys)
                  (setenv "RUST_LIB_SRC"
                          (string-append (assoc-ref inputs "rust-src")
                                         "/lib/rustlib/src/rust/library")))))))))))
