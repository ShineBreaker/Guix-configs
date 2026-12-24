# kernel/ — CachyOS 极简白名单内核配置

内核包定义在 `lib/shared/linux-cachyos.scm`，资产在本目录（`files/kernel/`）：`config.scm` 只加载一个设备档案。内核版本、源码来源与通用语义 pin 在定义文件内维护；本机硬件事实、设备 pin、设备补丁与正向白名单在本目录维护。

## 1. 文件职责

| 文件 / 路径                       | 核心职责                                                                                              | 维护规则                                  |
| --------------------------------- | ----------------------------------------------------------------------------------------------------- | ----------------------------------------- |
| `../lib/shared/linux-cachyos.scm` | 包定义（`%cachyos-version`、`%cachyos-origin`、Rust 工具链 native inputs）、通用语义 pin `%kernel-common-configs`、组装与 `verify-config` 构建入口 | **版本升级入口**；导出 `linux-cachyos`    |
| `redmibook-minimal.defconfig`     | 本机正向白名单（`savedefconfig` 语法），覆盖硬件与启动必需子系统；由 `customize-linux` 作为 `#:defconfig` | 只列正向前置项；硬件变更时同步改设备档案  |
| `redmibook-pro-16-2024.scm`       | 设备层：头部记录实机硬件探针；导出 `%machine-pin-configs`、`%machine-configs` 与 `%machine-patches`   | 换机新建同构文件并改主文件 load 行        |
| `patches/*.patch`                 | 设备专属内核补丁，由同目录 machine `.scm` 的 `%machine-patches` 引用，主文件组装时叠加到 source 上      | 一补一文件；换机时新 machine 给空列表    |

设备层只保留硬件 pin 与补丁；通用性能/调度/安全反选集中在 `%kernel-common-configs`。

组装的唯一表达式在主文件里：`#:configs (append %kernel-common-configs %machine-configs)`。`modify-defconfig` 先把 `configs` 中出现的键从 defconfig 删除再追加，因此 defconfig 与 pin 同键时以 pin 为准；**同一 `configs` 列表内不可出现重复键**，否则 `verify-config` 会以重复配置报错。

```mermaid
flowchart LR
  A[redmibook-minimal.defconfig<br/>正向白名单] --> C[modify-defconfig<br/>同键后者胜]
  B1[%kernel-common-configs<br/>通用语义 pin] --> C
  B2[%machine-pin-configs<br/>设备硬件 pin] --> C
  C --> D[(make guix_defconfig<br/>verify-config)]
  D --> E[linux-cachyos + Machine patches<br/>+ rust/rust-bindgen/rust-src]
```

> **覆盖规则**：反选项写成裸符号（`"CONFIG_FOO"`），`modify-defconfig` 会生成 `# CONFIG_FOO is not set`；正选写成 `"CONFIG_FOO=y"` / `=m` / 字符串。`verify-config` 对照最终 `.config` 与 `arch/x86/configs/guix_defconfig`，任何依赖不满足或符号名失效都会被点名。

## 2. 三条维护路径

**升级内核版本**：改 `%cachyos-version`，再用 `guix hash <cachyos-<新版本>.tar.gz>` 算出的 base32 改 `origin` 里的 `(content-hash "...")`。必须是**字符串单参数形式**——`(sha256 …)` 兼容写法与 `(content-hash bv sha256)` 都靠 syntax-case 匹配 sha256 字面量，而本模块作用域里 `(gcrypt hash)` 的同名绑定会让匹配失效；字符串单参形式经卫生展开引入 sha256，不受遮蔽影响。

**换硬件平台**：采集硬件事实（`lspci -nnk`、`lsusb`、`lsmod`、`cat /proc/asound/cards`）写进新 `<设备>.scm` 头部 → 在 `redmibook-minimal.defconfig` 列出该机正向白名单 → 在新设备档案里 pin 本机必需驱动与补丁（`%machine-patches` 可为空）→ 改 `lib/shared/linux-cachyos.scm` 的组合；如换机不用 Rust Binder，可在通用档移除 Rust 相关项并清理 native inputs。

**调优**：性能/调度/安全类选项只改 `%kernel-common-configs`；设备专属驱动 pin 改 `<设备>.scm` + 白名单。符号与 Kconfig 漂移由构建期 `verify-config` 点名，按 mismatch 列表调整即可。

## 3. 验证流程（改 Kconfig 或设备档案后必做）

```bash
python3 tools/check-scheme-comments.py   # 注释规范
./apply.scm --print reconfigure          # 核对将执行的 argv，不启动 Guix 或 sudo
guix time-machine -C "$PWD/channel.lock" -- system build config.scm -d   # 求值到 derivation，不构建
```

真正校验 Kconfig 并产出内核必须触发一次无特权内核构建：

```bash
guix time-machine -C channel.lock -- build \
  -e '(begin (load "machines.scm") (load "information.scm") (load "lib/shared/linux-cachyos.scm") linux-cachyos)'
```

`customize-linux` 在构建期执行 `modify-defconfig` → `make guix_defconfig` → `verify-config`；失败时从 `/tmp/guix-build-linux-cachyos-*.drv-0` 保留的构建目录按 mismatch 符号调整白名单或 pin。也可在独立目录用 `(guix build kconfig)` 的 `modify-defconfig` / `verify-config` 做快速本地验证；本地需让 `rustc`、`bindgen`、`pahole` 在 `PATH` 中并设置 `RUST_LIB_SRC` 指向 rust-src 输出，才能求出 `CONFIG_RUST=y` 与 `CONFIG_DEBUG_INFO_BTF=y`。

**构建后核对**：新产物 `bzImage` 的嵌入配置可用 `scripts/extract-ikconfig` 提取并与 `lib/modules/7.4.0/modules.order` 逐符号核对；`.ko.zst` 列表与 `lsmod` 归一化后比对（构建产物模块名为连字符，`lsmod` 为下划线）。

## 4. 关键约束与符号事实

<critical>
1. **最小正配置的默认门控**：极简 `defconfig` 会让不少菜单门控落回默认 `n`，门控层级必须在白名单或通用档显式启用（当前已钉 `SMP`、`PCI`、`MODULES`、`MD`、`NET`、`INET`、`NET_SCHED`、`TCP_CONG_ADVANCED`、`DEBUG_KERNEL`、`SECURITY`、`PSI`、`IIO`、`SND_SOC_SOF_TOPLEVEL`、`NETFILTER_ADVANCED`、`INPUT_MISC`/`INPUT_JOYSTICK`/`INPUT_TOUCHSCREEN` 等）。漏写会在 `.config` 里以 `# not set` 出现，由 `verify-config` 报 mismatch。
2. **必砍死肉的语义反选**：`DRM_XE`、`IKHEADERS`、`SECURITY_TOMOYO`、`SECURITY_LOADPIN`、`STACK_TRACER`、`HWLAT_TRACER`、`TIMERLAT_TRACER`、`OSNOISE_TRACER`、`FTRACE_SYSCALLS`、`SCHEDSTATS`、`SCHED_TRACER`、`MEMTEST`、`X86_DECODER_SELFTEST`、`EARLY_PRINTK_DBGP`、`EARLY_PRINTK_USB_XDBC` 均在 `%kernel-common-configs` 用裸符号反选。
3. **7.4 符号命名**：Binder 只有 Rust 实现 `ANDROID_BINDER_IPC_RUST`（`ANDROID_BINDER_DEVICES` 默认生成 `binder,hwbinder,vndbinder`；`ANDROID_BINDER_IPC`/`ANDROID_BINDERFS`/`ASHMEM` 符号已不存在）；TPM 为 `TCG_TPM`/`TCG_TIS`/`TCG_TIS_CORE`/`TCG_CRB`（非 `TPM_TIS`/`TPM_CRB`）；Thunderbolt 已并入 `USB4`（不再有 `CONFIG_THUNDERBOLT`）；无 `X86_PLATFORM_DRIVERS_INTEL` 符号，`BITLAND_MIFS_WMI` 直接位于 `drivers/platform/x86`；`sha256`/`sha512` 模块由 `CONFIG_CRYPTO_SHA256`/`CONFIG_CRYPTO_SHA512` 生成，无独立的 generic/ssse3 模块名；USB 网卡符号为 `USB_RTL8152` 与 `USB_NET_AX88179_178A`；Xbox 手柄走 `JOYSTICK_XPAD`/`HID_MICROSOFT`，无 `HID_XBOX*` 符号；Goodix 指纹是 USB 用户态 libfprint，内核只有触摸屏 `TOUCHSCREEN_GOODIX`。
4. **BTF、BBR3 与 sched_ext**：`CONFIG_DEBUG_KERNEL=y` 是 `DEBUG_INFO` choice 的门控；`CONFIG_DEBUG_INFO_DWARF4=y` 选入 `DEBUG_INFO`（缩减构建期调试信息体积），再开 `CONFIG_DEBUG_INFO_BTF=y`；`CONFIG_DEBUG_INFO_REDUCED` 与 `DEBUG_INFO_BTF` 互斥，保持反选。CachyOS `tcp_bbr3.c` 与上游 `tcp_bbr.c` 共用同名 `tcp_bbr_check_kfunc_ids` BTF kfunc 集，内置 `TCP_CONG_BBR3=y` 且启用 BTF 时须反选 `CONFIG_TCP_CONG_BBR`。`SCHED_CLASS_EXT` 与 `NET_SCH_BPF` 依赖 `BPF_SYSCALL`/`BPF_JIT`/`DEBUG_INFO_BTF`。`linux-cachyos` 的 native inputs 追加 `rust`、`rust-bindgen-cli`、`rust-src` 并在 configure 前设置 `RUST_LIB_SRC`。
5. **initrd 模块白名单**：`lib/system/kernel.scm` 的 `%system-initrd-modules` 只列真实 `=m` 模块（`nvme`、`dm-crypt`、`aesni-intel`、`usbhid`、`hid-generic`、`usb-storage`、`uas`、`nls_iso8859-1`），经 `%system-kernel` 的 `base-initrd-modules` 包属性覆盖 `operating-system-initrd-modules`；`btrfs`、`xts`/`sha256`/`sha512`、`tpm_crb`/`tpm_tis`（`TCG_*` `=y`）等内建驱动不列入。`flat-linux-module-directory` 会从 `.modinfo` 递归补齐依赖并自动跳过内建模块。
6. **启动底线钉住**：`%kernel-common-configs` 显式钉住 `X86_X2APIC=y`、`IRQ_REMAP=y`、`INTEL_IOMMU=y`、`INTEL_IOMMU_DEFAULT_ON` 反选、`INTEL_IDLE=y`、`ACPI_DPTF=y`、`HIDRAW=y`、`MODULE_DECOMPRESS=y`、`FONTS=y`/`FONT_TER16x32=y`、`FRAMEBUFFER_CONSOLE_DEFERRED_TAKEOVER=y`、`PRINTK_TIME=y` 与核心加密算法内建，`%machine-pin-configs` 钉住 `DRM_I915_FORCE_PROBE="*"`，防止白名单收敛或升级静默破坏实机启动。
6. **CPU 拓扑与 NUMA**：`CONFIG_MAXSMP` 反选后 `CONFIG_NR_CPUS=32`（覆盖 22 线程）生效，`CONFIG_NUMA=y` + `CONFIG_NUMA_BALANCING=y` + `CONFIG_NUMA_BALANCING_DEFAULT_ENABLED` 反选；`kernel.numa_balancing=0` 的 sysctl 键依赖 `NUMA_BALANCING` 存在，不可丢。
7. **模块压缩与签名**：`CONFIG_MODULE_COMPRESS_ZSTD=y`，产物与本机 `lib/modules` 的 `.ko.zst` 一致；模块签名关闭，外部模块（如 v4l2loopback）无需签名即可加载。
</critical>

## 5. 当前配置要点

- **性能与调度**：`CONFIG_CACHY=y`、`CONFIG_X86_NATIVE_CPU=y`、`CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE_O3=y`、`CONFIG_HZ_1000=y`/`NO_HZ_IDLE`、`CONFIG_PREEMPT_DYNAMIC=y`/`PREEMPT_LAZY=y`、`CONFIG_LRU_GEN=y`/`LRU_GEN_ENABLED`/`LRU_GEN_WALKS_MMU`、`CONFIG_TRANSPARENT_HUGEPAGE_MADVISE=y`、`CONFIG_ZSWAP=y`/`ZSWAP_DEFAULT_ON`/`ZSWAP_COMPRESSOR_DEFAULT_ZSTD`、`CONFIG_CRYPTO_ZSTD=y`、`CONFIG_TCP_CONG_BBR3=y`/`DEFAULT_BBR3=y`/`DEFAULT_TCP_CONG="bbr3"`、`CONFIG_NET_SCH_FQ=y`/`NET_SCH_CAKE=m`、`CONFIG_DEBUG_INFO_BTF=y`/`SCHED_CLASS_EXT=y`/`NET_SCH_BPF=y`。
- **硬件覆盖**：Meteor Lake Arc i915（`DRM_I915=m`，`DRM_XE` 显式关闭）+ NPU `DRM_ACCEL_IVPU=m`；AX211 `IWLWIFI`/`IWLMVM`/`IWLMLD` + `BT`/`BT_HCIBTUSB`/`BT_INTEL`；SOF-MTL + HDA ALC256 + HDMI + SoundWire + DMIC；I2C HID 触摸板、Goodix 触摸屏驱动、USB UVC、USB4/TBT4/UCSI、Bitland MIFS WMI + `REDMI_WMI`、TPM 2.0 CRB/TIS、INT340X/HFI/TCC/RAPL/POWERCAP、Intel ISH + MEI GSC、LPSS/I2C DesignWare/PINCTRL Meteor Lake、MTD SPI NOR。
- **容器与虚拟化**：Waydroid 用 Rust Binder 内建；KVM/KVM_INTEL、VFIO/IOMMUFD、NTSYNC、命名空间与 cgroups、bridge/veth/tun/macvlan、nftables/NF_TABLES/NF_CONNTRACK/NF_NAT、WireGuard、VIRTIO/VHOST/VSOCK 均编为模块；`%system-kernel-loadable-modules` 只保留 `v4l2loopback-linux-module`。
- **启动与存储**：NVMe 模块 + `BTRFS_FS=y` + `DM_CRYPT=m`（LUKS）+ `CRYPTO_AES_NI_INTEL=m` + `CRYPTO_XTS`/`CRYPTO_SHA256`/`CRYPTO_SHA512` 内建、TPM 内建、`EXT4_FS=y`、VFAT/FAT/EXFAT/NTFS3/OVERLAY 模块、FUSE/TMPFS/EFIVAR_FS/EFI_STUB 内建；`MAGIC_SYSRQ=y` 保 `kernel.sysrq` sysctl。
- **内核参数**：`lib/system/kernel.scm` 只保留 `resume=<swap-uuid>`、机器档案硬件参数、`kvm.ignore_msrs=1`/`report_ignored_msrs=0`、`loglevel=3`、`nowatchdog`、`threadirqs`、`zswap.max_pool_percent=35`；`preempt=lazy`、`zswap.enabled`/`zswap.compressor` 由内建配置默认承担，`%default-kernel-arguments` 自带 `quiet` 与 `modprobe.blacklist=usbmouse,usbkbd`。
