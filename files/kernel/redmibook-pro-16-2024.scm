;;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;;
;;; SPDX-License-Identifier: MIT
;;;
;;; RedmiBook Pro 16 2024 内核配置（Intel Meteor Lake 平台）
;;;
;;; 硬件事实（本机实机采集）：
;;;   CPU    Core Ultra 7 155H（Meteor Lake，6P+8E+2LP-E，22 线程，单 NUMA 节点）
;;;   GPU    Arc 核显（i915）+ NPU（intel_vpu，DRM_ACCEL_IVPU）
;;;   WiFi   AX211 CNVi（iwlwifi/iwlmvm/iwlMLD）/ BT 8087:0033（btusb+btintel）
;;;   音频   SOF-MTL 拓扑 + Realtek ALC256 + DMIC（无独立功放）
;;;   触摸板 GXTP7300（i2c-hid + hid-multitouch）
;;;   指纹   Goodix 27c6:689a（USB，用户态 libfprint，无需内核驱动）
;;;   摄像头 USB UVC（内摄+外接均走 UVC，无 MIPI IPU）
;;;   存储   YMTC PC300 NVMe / TPM 2.0 CRB / TBT4 + USB4
;;;   扩展   USB 转接坞 AX88179 千兆网（cdc_ncm / ax88179_178a）
;;;   ODM    宝龙达（Bitland）：EC/BIOS 走 MIFS/MiInterface WMI
;;;          接口（B60BFB48），in-tree 驱动覆盖风扇转速读取
;;;          （CPU/GPU/SYS hwmon）、性能模式（platform_profile 四档）
;;;          与手动风扇全速开关（fan_boost）
;;;
;;; 设备层只保留本机硬件 pin 与设备补丁；正向白名单在
;;; redmibook-minimal.defconfig，通用语义 pin 在 lib/shared/linux-cachyos.scm。
;;; 换设备：新建 files/kernel/<设备>.scm（导出同名 %machine-configs）
;;; 并改 lib/shared/linux-cachyos.scm 的 load 行。

(use-modules (guix gexp))

;; 硬件钉住
;; 本机硬件符号显式钉住，防止极简 defconfig 漂移丢驱动。
(define %machine-pin-configs
  (list
   ;; 无线/蓝牙（AX211 CNVi）
   "CONFIG_IWLWIFI=m"
   "CONFIG_IWLMVM=m"
   "CONFIG_IWLMLD=m"
   "CONFIG_BT=m"
   "CONFIG_BT_HCIBTUSB=m"
   "CONFIG_BT_INTEL=m"
   ;; 显示/GPU/NPU；xe 在通用档显式反选，i915 显式开启全平台探测
   "CONFIG_DRM_I915=m"
   "CONFIG_DRM_I915_FORCE_PROBE=\"*\""
   "CONFIG_DRM_ACCEL_IVPU=m"
   ;; 音频：SOF Meteor Lake + HDA codec 路径
   "CONFIG_SND_HDA_INTEL=m"
   "CONFIG_SND_HDA_CODEC_REALTEK=m"
   "CONFIG_SND_HDA_CODEC_HDMI=m"
   "CONFIG_SND_SOC_SOF_PCI=m"
   "CONFIG_SND_SOC_SOF_INTEL_TOPLEVEL=y"
   "CONFIG_SND_SOC_SOF_METEORLAKE=m"
   "CONFIG_SND_SOC_SOF_HDA_LINK=y"
   "CONFIG_SND_SOC_SOF_HDA_AUDIO_CODEC=y"
   "CONFIG_SOUNDWIRE=m"
   "CONFIG_SOUNDWIRE_INTEL=m"
   "CONFIG_SND_SOC_SOF_INTEL_SOUNDWIRE=m"
   "CONFIG_SND_SOC_INTEL_SKL_HDA_DSP_GENERIC_MACH=m"
   ;; 摄像头与输入（触摸板 I2C HID）
   "CONFIG_USB_VIDEO_CLASS=m"
   "CONFIG_I2C_HID_ACPI=m"
   "CONFIG_HID_MULTITOUCH=m"
   "CONFIG_IIO=y"
   "CONFIG_HID_SENSOR_HUB=m"
   "CONFIG_HID_SENSOR_ALS=m"
   "CONFIG_HID_SENSOR_CUSTOM_SENSOR=m"
   ;; BIOS SPI NOR flash（/dev/mtd0-3，固件工具读写）
   "CONFIG_MTD_SPI_NOR=m"
   ;; 平台外设
   "CONFIG_I2C_I801=m"
   "CONFIG_SPI_INTEL_PCI=m"
   "CONFIG_PINCTRL_METEORLAKE=m"
   "CONFIG_INTEL_ISH_HID=m"
   "CONFIG_INTEL_ISH_FIRMWARE_DOWNLOADER=m"
   "CONFIG_MFD_INTEL_LPSS_ACPI=m"
   "CONFIG_MFD_INTEL_LPSS_PCI=m"
   "CONFIG_INTEL_MEI_ME=m"
   "CONFIG_INTEL_MEI_GSC=m"
   "CONFIG_INTEL_MEI_GSC_PROXY=m"
   "CONFIG_INTEL_VSEC=m"
   "CONFIG_INTEL_PMT_TELEMETRY=m"
   "CONFIG_INTEL_PMC_CORE=m"
   ;; USB4 设备（模块名 thunderbolt）与 USB-C UCSI
   "CONFIG_USB4=m"
   "CONFIG_TYPEC_UCSI=m"
   ;; 风扇/性能模式管控（Bitland MIFS WMI，内置进内核本体）
   "CONFIG_ACPI_WMI=y"
   "CONFIG_BITLAND_MIFS_WMI=y"
   ;; USB 转接坞千兆网
   "CONFIG_USB_NET_CDC_NCM=m"
   "CONFIG_USB_RTL8152=m"
   "CONFIG_USB_NET_AX88179_178A=m"))

;; 本机配置
;; 设备 pin 列表直接构成 %machine-configs，由通用档与设备档拼接。
(define %machine-configs
  %machine-pin-configs)

;; 本机补丁
;; 上游 bitland-mifs-wmi 补丁忽略 EC 供电类型探测，仅以 AC 存在放行性能模式。
(define %machine-patches
  ;; 仅按 AC 存在放行两档性能模式，电池下仍不可用
  (list (local-file (string-append (dirname (current-filename))
                     "/patches/0001-platform-x86-bitland-mifs-wmi-allow-USB-C-supply.patch"))))
