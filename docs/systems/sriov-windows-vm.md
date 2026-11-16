<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# Meteor Lake 核显 SR-IOV 直通 Windows 11 — 实施细节

把 `0000:00:02.0` 的虚拟功能（VF，`00:02.1`–`00:02.7`）直通给 Windows 11 游戏测试机，渲染走 VF、显示走 LookingGlass 或 Sunshine/Moonlight。第零节是宿主侧编排，其余章节覆盖 Windows guest 侧、GOP romfile、客户端工具与故障处理。

## 零、宿主侧编排（已落地）

### 0.1 三层配置

| 层       | 位置                                       | 内容                                                                                                                                                                       |
| -------- | ------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 模块     | jeans `i915-sriov-linux-module`            | `linux-module-build-system` 包，不写 `#:linux`；`operating-system` 的 `kernel-loadable-modules` 会经 `gnu/services.scm` 的 `package-for-kernel` 把它重绑到 `linux-cachyos` |
| 内核参数 | `source/config.org` 的 `kernel-configs` 块 | `intel_iommu=on`、`i915.enable_guc=3`、`i915.max_vfs=7`、`module_blacklist=xe`                                                                                             |
| 运行期   | `kernel-module-services` 块                | 预加载 `vfio-pci`；udev 规则把 `00:02.1`–`00:02.7` 从宿主驱动摘除并绑到 `vfio-pci`；`i915-sriov-vfs` one-shot 服务写入 `sriov_numvfs=7`                                    |

`module_blacklist=xe` 是必需的：SR-IOV 补丁在 i915 侧，xe 抢占物理功能会让 VF 建不出来。

### 0.2 打包时踩到的两个坑

**`#:linux` 不能写进包定义。** `package-for-kernel` 用 `substitute-keyword-arguments` 替换包 `arguments` 里的 `#:linux` 关键字；包定义里显式写死内核，重绑逻辑就接管不了，模块会对错误的内核编译。同机 `v4l2loopback-linux-module` 是同一机制的先例，其 vermagic 实测为 `7.3.4 SMP preempt mod_unload`。

**`kvmgt.o` 会让整个构建失败。** 上游 Makefile 无条件 `obj-m += kvmgt.o`，而 `gvt/Makefile` 的对象列表挂在 `kvmgt-$(CONFIG_DRM_I915_GVT)` 上。本机 machine trim 关掉了 GVT-g（`CONFIG_DRM_I915_GVT=n`），`kvmgt-y` 为空，`ld` 链接没有输入对象的复合目标时报 `ld: read in flex scanner failed`。包定义在 `unpack` 后删掉 `obj-m += kvmgt.o` 一行；kvmgt 是 GVT-g 的 KVM 侧支持，与 SR-IOV 无关。

### 0.3 部署顺序

```bash
# 1) jeans 侧：补签未签名提交（pinentry 需要可见的图形会话）
cd ~/Projects/dotfiles/guix/jeans
git commit --amend --no-edit -S
git push

# 2) Guix-configs 侧：重新锁定频道并重建
cd ~/Projects/dotfiles/guix/Guix-configs
blue update          # 重新生成 source/channel.lock，锁定新 jeans 提交
blue --dry-run rebuild
sudo blue rebuild    # 由人工执行
```

`blue update` 不可省略：`source/channel.lock` 仍指着打包前的 jeans 提交，直接 rebuild 会报 `i915-sriov-linux-module: 未绑定变量`。

### 0.4 宿主验收

重启后依次确认（任何一步不符就不要继续配虚拟机）：

```bash
# 模块：三个 .ko 落在 updates/ 且 vermagic 与内核一致
modinfo -n i915
ls /lib/modules/$(uname -r)/updates/drivers/gpu/drm/i915/ 2>/dev/null || \
  ls /run/current-system/kernel/lib/modules/$(uname -r)/updates/drivers/gpu/drm/i915/

# PF 仍在 i915，VF 全部在 vfio-pci
cat /sys/devices/pci0000:00/0000:00:02.0/sriov_numvfs    # 期望 7
lspci -nnk -s 00:02                                             # 00:02.0 是 i915，00:02.1-7 是 vfio-pci

# VF 不应产生 render node
ls /dev/dri/                                                     # 期望只有 card1 与 renderD128

# kvmfr 设备属组必须是 kvm（QEMU 以 nobody:kvm 运行）
ls -l /dev/kvmfr0                                                # 期望 root kvm 0660
```

`/dev/dri` 出现 `renderD129` 以后的节点，说明 udev 规则没生效，VF 回到了 i915。

## 前置：Meteor Lake 不能走 legacy 直通

宿主实测（`lspci` / sysfs，2026-11-16）：

| 项                | 值                                           |
| ----------------- | -------------------------------------------- |
| PF 地址           | `0000:00:02.0`                               |
| ID                | `8086:7d55`（Meteor Lake-P Intel Arc）rev 08 |
| PF 驱动           | `i915`（dkms 版）                            |
| `sriov_totalvfs`  | 7                                            |
| `sriov_numvfs`    | **0**（尚未创建）                            |
| `sriov_vf_device` | `7d55`（VF 与 PF 同 ID）                     |
| 显示输出          | eDP-1（内屏）、DP-1/2/3、HDMI-A-1            |

工具链实测：

| 组件      | 本机版本       | 要求                 | 判定 |
| --------- | -------------- | -------------------- | ---- |
| `qemu`    | 10.2.1         | ≥ 10.1（见下）       | ✅   |
| `libvirt` | 11.5.0         | 支持 `hostdev`/`rom` | ✅   |
| 内核      | 7.3.4          | 6.18.x ~ 7.3.x       | ✅   |
| `swtpm`   | 0.10.2（频道） | TPM 2.0 给 Win11     | ✅   |

上游 `strongtz/i915-sriov-dkms` 当前 release `2026.11.05` 明确要求内核 `6.18.x ~ 7.3.x`，且 **host 与 guest 双侧都要装该模块**（[README](https://github.com/strongtz/i915-sriov-dkms#required-kernel)）。

## 前置：Meteor Lake 不能走 legacy 直通

这是本文最重要的一条，直接推翻上游 Windows 文档里的示例配置。

QEMU 在 `dd69d846` 里把 IGD 的 legacy 模式**限制到 Gen6–Gen9**（Sandy Bridge ~ Comet Lake），理由是 Intel 只为到 Gen9 的 IGD 提供 legacy VBIOS，且 SeaBIOS 只能处理 Gen9 之前的 32 位 BDSM 寄存器：

> Intel only provides legacy VBIOS for IGD up to Gen9, and there is no CSM support on later devices. [...] Since legacy mode requires VGA capability, restrict it to Gen6 through Gen9 devices.
> —— [qemu@dd69d84](https://github.com/qemu/qemu/commit/dd69d846046f697863ebbd18f9a3544d36720476)

Meteor Lake 是 Xe-LPG（Gen12.7），远超 Gen9。结论：

- `x-vga=on` / Proxmox 的 `x-vga=1` / `legacy-igd=1` **在 MTL 上不成立**，属过时配置。
- QEMU 10.1 之前 MTL 会直接报 `IGD device 0000:00:02.0 is unsupported in legacy mode, try SandyBridge or newer`；10.1+ 明确拒绝 legacy（[intel-igpu-passthru 脚注 3/4](https://github.com/LongQT-sea/intel-igpu-passthru)）。
- 上游 `install-windows-guest.md` 里 `hostpci0: ...,x-vga=1` 是 2025 年初针对 ADL/RPL 台式 + 旧 QEMU 的写法，**不要照抄**。

社区侧同样印证：`#426` 里 @tomalta 的结论是"移除 Primary GPU 标志（`x-vga=1`）就修好了"（[issue #426](https://github.com/strongtz/i915-sriov-dkms/issues/426)）。

另外，SR-IOV 的 VF 在 PCI class 上是 **Video device（0x0380）** 而非 VGA controller（0x0300）——上游 `block-vfs.md` 的 `lspci` 样例写得很清楚。QEMU 的 IGD quirk（`x-igd-lpc`、`x-igd-opregion`、`x-igd-gms`、BDSM 改写）全部挂在 `vfio_is_base_display()` 判定下，只对 VGA class 生效。**VF 直通天然用不上这些参数，也不需要**。

## 一、Intel GOP EFI romfile 提取

romfile 的作用：给 guest 提供 option ROM，内含 VBT（Video BIOS Table）与 GOP 驱动。Windows 的 Intel 驱动初始化时需要 VBT，缺了容易落到 Code 43。

### 1.1 首选：直接用现成 ROM（跳过提取）

`LongQT-sea/intel-igpu-passthru` 发布了按平台预提取的 OpROM，BSD-2-Clause 授权，且明确声明兼容 SR-IOV VF 的 Code 43 修复（[仓库](https://github.com/LongQT-sea/intel-igpu-passthru)）。Meteor Lake 对应：

| 文件                      | 大小     | SHA256                                                             |
| ------------------------- | -------- | ------------------------------------------------------------------ |
| `ARL_MTL_GOPv22_igd.rom`  | 162816 B | `96b35a3cc2be0e6ad2fd4e0837303a5491ee7751a8e4f091eef67f79687bc6dc` |
| `Universal_noGOP_igd.rom` | 17920 B  | `d1c95f6062eba9d3164263bf11626d5d958d82439525d41570256e5a72d9b18f` |

```bash
# 下载并校验（以 MTL 平台 ROM 为例）
curl -L -o /tmp/igd.rom \
  https://github.com/LongQT-sea/intel-igpu-passthru/releases/download/v0.1/ARL_MTL_GOPv22_igd.rom
sha256sum /tmp/igd.rom
# 期望 96b35a3cc2be0e6ad2fd4e0837303a5491ee7751a8e4f091eef67f79687bc6dc

sudo install -Dm644 /tmp/igd.rom /var/lib/libvirt/vbios/igd-mtl.rom
```

版本号与哈希见 [release v0.1](https://github.com/LongQT-sea/intel-igpu-passthru/releases/tag/v0.1)。

注意两条来自同一仓库的限制：

- **Meteor Lake / Arrow Lake / Lunar Lake 需要 QEMU 10.1+**，本机 10.2.1 满足。
- `Universal_noGOP_igd.rom` 是兜底：不含 GOP，**guest 驱动加载完成后**才有显示输出（[脚注 2](https://github.com/LongQT-sea/intel-igpu-passthru)）。用在 UPT 模式或其它 ROM 全部失败时。

### 1.2 备选：自己从固件提取

上游给的流程（[install-windows-guest.md](https://github.com/strongtz/i915-sriov-dkms/blob/master/docs/install-windows-guest.md)）是给**台式主板 BIOS** 用的：下载厂商 `.cap`，用 UEFITool 搜 UTF-16LE 字符串 `Intel(R) GOP Driver`，`Extract body`。

搜索串与其解码结果（已本地验证）：

```
49006e00740065006c00280052002900200047004f0050002000440072006900760065007200
→ "Intel(R) GOP Driver"
```

Linux 上的等价做法：Guix 主频道有 `uefitool` 0.28.0（GUI）、`flashrom` 1.8.0、`ifdtool` 26.09。

```bash
# 1) 准备一个固件镜像文件（见下面的来源选项），假设为 fw.bin
# 2) 用 GUI 打开、Ctrl+F 搜上面那串 hex、右键 Extract body 存出 .efi/.bin
guix shell uefitool -- uefitool fw.bin   # 或 gnome 里直接开

# 3) 校验拿到的文件是不是真的 GOP 模块（不是整个卷）
xxd -l 64 out.efi        # PE32 头应以 "MZ" 开头
```

**固件镜像从哪来**（笔记本与台式的差别所在）：

| 途径                 | 命令                                                               | 笔记本可行性                                                          |
| -------------------- | ------------------------------------------------------------------ | --------------------------------------------------------------------- |
| 厂商 BIOS 更新包解包 | `7z x BIOS.exe` / `innoextract` / `cabextract`，得到 `.cap`/`.bin` | 中——取决于厂商是否打包纯固件镜像                                      |
| 直接读 SPI Flash     | `guix shell flashrom -- sudo flashrom -p internal -r fw.bin`       | 低——笔记本普遍有 BIOS Lock/PRR/FLOCKDN 写保护，且需关内核 lockdown    |
| sysfs / EFI 运行时   | —                                                                  | 不可行——`/sys/firmware/efi/` 只暴露 ESRT 与 efivars，没有完整固件镜像 |
| 现成 ROM 库          | 见 §1.1                                                            | **高——推荐**                                                          |

> **推断（未实测）**：Meteor Lake 笔记本（Xiaomi 设备，subsystem `1d72:2309`）的固件大概率只能从厂商 Windows 更新包里取。`flashrom` 在笔记本上读全片通常被 ME 写保护挡住，除非已有 `--ifd -i bios` 且 ME 处于可读状态。若 §1.1 的 `ARL_MTL_GOPv22_igd.rom` 能正常点亮，就不必走这条路。

### 1.3 Meteor Lake 笔记本是否适用上游的提取流程

分两层看：

- **字符串与工具链适用**：GOP 模块的标识符 `Intel(R) GOP Driver` 在各代都一致，UEFITool 搜得到就能抽。
- **"用哪份 BIOS 无所谓"这条不适用**。上游原文说 "I suspect any motherboard BIOS would work as long as it is for Alder/Raptor Lake Desktop Platform"——那是 ADL/RPL 台式同代通用的经验。MTL 是不同显示架构（Xe-LPG），VBT 结构与 GOP 版本都变了，**必须用 MTL/ARL 平台的 ROM**，即 §1.1 的 `ARL_MTL_GOPv22_igd.rom`（GOP v22）。

### 1.4 不带 romfile 会怎样

QEMU 源码给出精确行为（[hw/vfio/pci.c](https://github.com/qemu/qemu/blob/master/hw/vfio/pci.c) 的 `vfio_pci_load_rom`）：

- 若 VFIO 报告的 ROM region size 为 0 → 置 `rom_read_failed`，打印
  `vfio-pci: Cannot read device rom at 0000:00:02.1`，并提示 `Skip option ROM probe with rombar=0, or load from file with romfile=`。
- **这是警告，不是致命错误**：虚拟机照常启动，只是 guest 侧该设备没有 option ROM。
- QEMU 的 ROM denylist 只含 Broadcom BCM 57810（[hw/vfio/pci-quirks.c](https://github.com/qemu/qemu/blob/master/hw/vfio/pci-quirks.c)），Intel IGD 不在其中，所以不会因设备型号被强制禁用。

因此「不带 romfile」的现实后果不是启动失败，而是**guest 拿不到 VBT**。两种走向：

- 设备管理器里出现带黄色感叹号的显卡，`Code 43`；
- 或驱动能起来但只能基本显示，3D/编解码不可用。

社区里确实存在不配 romfile 也成功的个例（[#426 中 @DexterMorgan311 的 N100 + Win10](https://github.com/strongtz/i915-sriov-dkms/issues/426)），但那是 N100（ADL-N）+ Win10 的组合。**Meteor Lake + Win11 目前没有可信的免 romfile 成功报告**，按需要 romfile 处理。

顺带一个实测细节：本机 PF 的 `/sys/bus/pci/devices/0000:00:02.0/rom` 是 `-rw------- root root`、大小 131072，非 root 不可读。libvirt 拉起的 qemu 能读与否取决于 VFIO 绑定后的 ROM region，与这个文件权限无直接关系；但如果将来手工把 ROM 文件放在 `/home` 下，注意 **`libvirt-qemu` 用户要能读**（见 §2.6）。

## 二、libvirt 直通 VF 的 XML

### 2.1 完整片段（可直接 paste 到 `virsh edit`）

```xml
<!-- ① 去掉一切模拟显卡：显示设 none -->
<video>
  <model type='none'/>
</video>

<!-- ② VF 直通本体 -->
<hostdev mode='subsystem' type='pci' managed='no'>
  <driver name='vfio'/>
  <source>
    <address domain='0x0000' bus='0x00' slot='0x02' function='0x1'/>
  </source>
  <rom bar='on' file='/var/lib/libvirt/vbios/igd-mtl.rom'/>
  <address type='pci' domain='0x0000' bus='0x06' slot='0x00' function='0x0'/>
</hostdev>
```

配套的 CPU / hyperv 段（Code 43 的关键，见 §3.4）：

```xml
<features>
  <acpi/>
  <apic/>
  <hyperv mode='custom'>
    <relaxed state='on'/>
    <vapic state='on'/>
    <spinlocks state='on' retries='8191'/>
    <vendor_id state='on' value='GenuineIntel'/>
  </hyperv>
  <vmport state='off'/>
</features>
<cpu mode='host-passthrough' check='none' migratable='off'>
  <topology sockets='1' dies='1' cores='6' threads='1'/>
</cpu>
```

`<os>` 用 OVMF（Guix 上必须显式给路径，见 §3.1）：

```xml
<os>
  <type arch='x86_64' machine='pc-q35-10.2'>hvm</type>
  <loader readonly='yes' type='pflash'>/run/current-system/profile/share/qemu/edk2-x86_64-code.fd</loader>
  <nvram template='/run/current-system/profile/share/qemu/edk2-i386-vars.fd'>/var/lib/libvirt/qemu/nvram/win11_VARS.fd</nvram>
</os>
```

### 2.2 逐项依据

| 元素                   | 取值                                 | 依据                                                                                                                                                                          |
| ---------------------- | ------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `hostdev/@managed`     | `no`                                 | 见 §2.3                                                                                                                                                                       |
| `driver/@name`         | `vfio`                               | libvirt 分配 `vfio-pci` 后端（[formatdomain](https://libvirt.org/formatdomain.html#host-device-assignment)）                                                                  |
| `source/address`       | `bus=0x00 slot=0x02 function=0x1` 起 | 上游规定只能直通 VF（`00:02.1`–`00:02.7`），**绝不直通 PF**，否则会带崩所有 VF（[README](https://github.com/strongtz/i915-sriov-dkms#manually-create-virtual-functions-vfs)） |
| `rom/@file`            | 绝对路径                             | 见 §1                                                                                                                                                                         |
| `rom/@bar`             | `on`                                 | 与 `file` 同用时意义不大，显式写出便于排查                                                                                                                                    |
| `video/model`          | `none`                               | 上游 "Display 设为 none"；等价于 QEMU `-vga none`                                                                                                                             |
| `<address type='pci'>` | 建议显式给                           | 避免 libvirt 自动分配到意料外的槽位；VF 在 guest 里是普通 PCI 设备，不需在 `00:02.0`                                                                                          |

**不需要的元素**（常见照抄导致的额外故障）：

- `x-vga=on` / `<video><model type='vga'/></video>`——MTL 上不成立，见 §前置。
- `x-igd-lpc=on`、`x-igd-opregion=on`、`x-igd-gms`——QEMU 的 IGD quirk 只对 VGA class 生效，VF 是 Video device，用不上。
- `<qemu:commandline>`——上面这份 XML 全部是 libvirt 原生表达，不需要注入 QEMU 参数。只有 LookingGlass 的 ivshmem 才需要（§4.3）。

### 2.3 `managed='no'` 还是 `'yes'`

两种都能跑，取舍在**关机时的 reattach 行为**：

- `managed='yes'`：libvirt 开机 detach、关机 reattach。VF 重新被 i915 接管时创建 render node，Wayland/mutter 处理 vGPU 热插拔有缺陷，会**整个 GNOME 会话崩溃**（[issue #8 中 @pg2web 的报告](https://github.com/strongtz/i915-sriov-dkms/issues/8)、[issue #279](https://github.com/strongtz/i915-sriov-dkms/issues/279)）。
- `managed='no'` + 预先手动 `virsh nodedev-detach`：VF 一直留在 `vfio-pci`，从不回到 i915，`/dev/dri` 里不会冒出新节点，宿主的图形会话不受影响。

配合上游 `block-vfs.md` 的 udev 规则（把 `00:02.[1-7]` 直接绑到 `vfio-pci`，VF 对宿主根本不可见），**推荐 `managed='no'`**。若 Lead 的宿主侧已经用 udev 预绑，`virsh nodedev-detach` 属重复动作；它不改变已绑定的设备，但报错与否取决于 libvirt 对「已无宿主动驱动」的判定，跑了无输出即可忽略。

### 2.4 VF 是否必须先绑 `vfio-pci`

上游 `block-vfs.md` 的立场是"强烈建议"而非硬性前置：VF 暴露给宿主会带来 GUI 崩溃、`intel_gpu_top` 误识别、转码失败等问题。它的验收标准写得很具体：

```bash
lspci -nnk -s 00:02          # PF 为 i915，VF 全部为 vfio-pci
ls /dev/dri/                 # 本机应只有 card1 与 renderD128（已实测），不应出现 renderD129+
```

udev 规则（[block-vfs.md](https://github.com/strongtz/i915-sriov-dkms/blob/master/docs/block-vfs.md)），注意把 device id 换成我们的 `0x7d55`：

```
ACTION=="add", SUBSYSTEM=="pci", KERNEL=="0000:00:02.[1-7]", ATTR{vendor}=="0x8086", ATTR{device}=="0x7d55", DRIVER!="vfio-pci", RUN+="/bin/sh -c 'echo $kernel > /sys/bus/pci/devices/$kernel/driver/unbind; echo vfio-pci > /sys/bus/pci/devices/$kernel/driver_override; modprobe vfio-pci; echo $kernel > /sys/bus/pci/drivers/vfio-pci/bind'"
```

Guix 上这条规则怎么落（`udev-rules-service`）、`vfio-pci` 怎么进 initrd，属宿主侧配置，由 Lead 负责；本文只需要知道**规则里的 device id 是 `0x7d55`，不是上游示例的 `0xa7a0`**（`cat /sys/bus/pci/devices/0000:00:02.0/sriov_vf_device` 已实测为 `7d55`）。

### 2.5 创建 VF（需要 root，属宿主侧）

```bash
echo 7 | sudo tee /sys/bus/pci/devices/0000:00:02.0/sriov_numvfs
lspci -nnk -s 00:02            # 应看到 00:02.1 ~ 00:02.7
```

宿主的 `i915.max_vfs=7` 内核参数、模块加载顺序由 Lead 负责；本文档给的是 guest XML 里的地址（`function=0x1` 起，按需换 `0x1`–`0x7`）。

### 2.6 ROM 文件的可读性

libvirt 以非 root 用户跑 qemu（Guix 上通常是 `qemu` 或 `libvirt-qemu`）。放进 `/var/lib/libvirt/` 下的 rom 文件要保证该用户可读：

```bash
sudo install -Dm644 /tmp/igd.rom /var/lib/libvirt/vbios/igd-mtl.rom
sudo chown root:root /var/lib/libvirt/vbios/igd-mtl.rom
ls -l /var/lib/libvirt/vbios/igd-mtl.rom
```

若 `virsh start` 报 `cannot open romfile` 或权限相关错误，先查 qemu 进程的实际 uid（`ps -o user= -C qemu-system-x86_64`），再核对该 uid 是否能读该路径。

## 三、Windows 11 guest 侧

### 3.1 装系统阶段

先按**普通 UEFI VM** 装完 Windows 11（此时可以有模拟显卡，方便看安装界面），再关机、删掉模拟显卡、加 VF。这是上游流程，也是社区一致做法——因为 VF 直通后没有控制台可看。

要点：

- `machine='pc-q35-10.2'`（q35 + OVMF）。
- OVMF 路径用 Guix 的绝对路径。qemu 自带 `edk2-x86_64-code.fd` 与 `edk2-i386-vars.fd`（firmware 描述见 `/gnu/store/.../share/qemu/firmware/60-edk2-x86_64.json`），也可以显式装 `ovmf-x86-64` 包用 `share/firmware/ovmf_code_x64.bin`。
- TPM 2.0：Win11 硬要求。

```xml
<tpm model='tpm-crb'>
  <backend type='emulator' version='2.0'/>
</tpm>
```

Guix 主频道有 `swtpm` 0.10.2；libvirt 需要能调起它，这同样属宿主侧配置。

- CPU 必须是 `host-passthrough`（上游：`set CPU as host`）。
- 装完立刻开远程桌面并确认本地账号有权限，然后关机改配置——**之后唯一的入口就是 RDP**，直到 §4 的显示通道搭好。

### 3.2 Intel Arc 驱动版本选择

这是当前最大的不确定项，按证据强弱分三档：

| 驱动版本                                   | 证据                                                                                                                                                                                                                                                      | 结论       |
| ------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------- |
| `32.0.101.8314`                            | [issue #426 @kikitux](https://github.com/strongtz/i915-sriov-dkms/issues/426)：明确说"VM 里能用的就是 8314，更新的版本都不行，直到 #1394 修好"                                                                                                            | **首选**   |
| `32.0.101.6460` / `32.0.101.6259`          | 上游 `install-windows-guest.md` 标题声明实测通过（ADL/RPL + Win11 24H2）                                                                                                                                                                                  | 次选       |
| 最新版（`32.0.101.8826`，2026-05-30 WHQL） | [igorslab](https://www.igorslab.de/en/intel-arc-graphics-driver-32-0-101-8826-whql-driver-game-on-support-arc-core-ultra/)、[videocardz](https://videocardz.com/driver/intel-arc-graphics-32-0-101-8826)。但 IGCIT #1394 的 VF 加载故障正是在 8826 上复现 | **先别用** |

下载策略：Intel 官网下载页默认只给最新版，历史版本靠 `downloadmirror.intel.com` 的固定路径，容易失效。两条可走的路：

1. **Intel Driver & Support Assistant**（`https://www.intel.com/content/www/us/en/support/detect.html`）——社区推荐用它跟随 WHQL 版本（[issue #378](https://github.com/strongtz/i915-sriov-dkms/issues/378)）。但它只会推最新版。
2. 需要锁旧版时，按版本号在 Intel 下载站/镜像检索 `.exe` 包。装完**立刻掐断驱动自动更新**：Windows Update → 高级选项 → 暂停更新里单独关掉驱动更新，或组策略「设备安装限制」里禁止未列出的设备。否则 Windows Update 会在某次重启后把驱动顶到 8826。

> **上游提醒**：Windows 大版本更新（半年一次）会把显卡驱动回滚到 2024 年底的古早版本，需要重装。Intel DSA 不会提示这一点（[issue #378](https://github.com/strongtz/i915-sriov-dkms/issues/378)）。

安装过程会**黑屏几分钟**——驱动接管显示时正常现象，不要急着判定失败，看宿主侧 VM 的 CPU 占用判断它还在干活（上游原话："give it a few minutes to do its thing"）。

### 3.3 组策略：让 RDP 会话用硬件渲染

策略名、路径与注册表值（来源：[Group Policy Search](https://gpsearch.extrememanual.net/en/computer/WindowsComponents/TS_GP_NODE/TS_TERMINAL_SERVER/TS_SESSIONS/TS_DX_USE_FULL_HWGPU)，策略 ID `TS_DX_USE_FULL_HWGPU`）：

| 项     | 值                                                                                                         |
| ------ | ---------------------------------------------------------------------------------------------------------- |
| 路径   | 计算机配置 → 管理模板 → Windows 组件 → 远程桌面服务 → 远程桌面会话主机 → 远程会话环境                      |
| 策略   | **Use hardware graphics adapters for all Remote Desktop Services sessions**                                |
| 注册表 | `HKLM\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services` → `bEnumerateHWBeforeSW`（REG_DWORD）= `1` |

不配这个策略时，RD Session Host 上的会话默认使用 **Microsoft Basic Render Driver**，即 RDP 里看到的是软件渲染，跑不出帧率。Win11 家庭版没有 `gpedit.msc`，用注册表法：

```powershell
New-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services' `
  -Name bEnumerateHWBeforeSW -PropertyType DWord -Value 1 -Force
```

注意：这条策略只解决**验证阶段**（RDP 里跑 dxdiag / 小游戏确认 GPU 活着）。正式游戏测试仍要走 §4 的显示通道，RDP 的 H.264 编码路径不适合测帧率。

### 3.4 Error 43：issue #426 的当前状态与绕过

[issue #426](https://github.com/strongtz/i915-sriov-dkms/issues/426)（ASRock NUC BOX-125H，Core Ultra 125H，Proxmox 9.1.6）**截至 2026-07-25 仍是 OPEN**，没有上游修复。围绕它的三条线索：

**线索一：`x-vga=1` 是负因素。** @tomalta 明确报告移除 Primary GPU 标志后问题消失。与 §前置的 QEMU 限制吻合。

**线索二：驱动版本敏感。** @kikitux 定位到 `32.0.101.8314` 可用，并指向 Intel 官方 tracker 的 [IGCIT #1394](https://github.com/IGCIT/Intel-GPU-Community-Issue-Tracker-IGCIT/issues/1394)。

**线索三：IGCIT #1394 给出了根因分析。** 该 issue 的结论段落（CLOSED，2026-06-30，Intel 侧 Support Request）：

> 驱动在检测到 **Microsoft Hyper-V 接口 + nested hypervisor 标志**时，走 Hyper-V 特有初始化路径，跳过了一次"accept-and-clear"状态转换；后续 `StartDevice` 的校验读到残留非零状态，返回 `STATUS_INVALID_PARAMETER` / `0xC000000D`，Windows 报 `CM_PROB_FAILED_POST_START` → Code 43。验证版本 `32.0.101.8826`（`igdkmdn64.sys` SHA-256 `AECB6FDE...`）。

把三条线索接起来（**下面是推断，非直接证据**）：

- KVM 上 `<hyperv mode='custom'>` 会通过 CPUID `0x40000000` 向 guest 暴露 `Microsoft Hv` 签名。若 guest 内部又开了 VBS/内存完整性/WSL2/Hyper-V 平台，它自己变成 hypervisor，nested 标志也出现——**两个条件同时满足**时命中的就是 #1394 的路径。
- 这解释了为什么"关闭核心内存隔离 / VBS"能修 Code 43（[issue #335 中 @dashdrm-streamlink 的最终结论](https://github.com/strongtz/i915-sriov-dkms/issues/335)、[Tom's Hardware 关 VBS 教程](https://www.tomshardware.com/how-to/disable-vbs-windows-11)）。
- 也解释了为什么设置 hyperv `vendor_id` 有时能绕过：把 `Microsoft Hv` 签名换掉后，驱动的 Hyper-V 检测分支失效。

**可执行的绕过清单**（按代价从低到高排）：

1. **去掉 `x-vga` / Primary GPU 标志**——零成本，先做。
2. **关 guest 内的 VBS 与内存完整性**（Windows 安全中心 → 设备安全性 → 内核隔离 → 内存完整性关闭；或注册表 `HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity\Enabled = 0`）。代价：Win11 安全功能损失，仅测试机可接受。
3. **卸载/禁用 guest 内的 `VirtualMachinePlatform`、`HypervisorPlatform`、`Windows Subsystem for Linux`、`Hyper-V`**（`Get-WindowsOptionalFeature -Online` 检查）。
4. **hyperv `vendor_id` 换成非 Microsoft 值**（`GenuineIntel` 或 `IrisXE`，两种社区报告都有效）：
   ```xml
   <hyperv mode='custom'>
     <relaxed state='on'/><vapic state='on'/><spinlocks state='on' retries='8191'/>
     <vendor_id state='on' value='GenuineIntel'/>
   </hyperv>
   ```
5. **降驱动到 `32.0.101.8314`**。
6. **完全移除 `<hyperv>` 段**（牺牲部分性能优化，换取驱动的 Hyper-V 检测分支彻底失效）。**这是最后手段**，与 §2.1 推荐的「保留 hyperv + 改 vendor_id」相反；只在 1–5 全试过仍失败时用。

> **未能验证**：以上组合没有人报告在 MTL + libvirt + Win11 上完整跑通。现有全部成功报告集中在 Proxmox（=`<hyperv>` + QEMU 直通）与 ADL/RPL 平台。本文的清单是从 root cause 倒推的合理排序，**首次实施务必逐项单变量验证**，不要一次全改。

### 3.5 dxdiag 验证

装完驱动后，先把"设备管理器里没有感叹号"当作最低门槛，再做功能验证。

**设备管理器**：显示适配器下应出现 `Intel(R) Arc(TM) Graphics` 或 `Intel(R) Graphics`，属性 → 常规显示"这个设备运转正常"，事件页无 `0xC000000D`。

**dxdiag**（RDP 会话里也能跑，但需先配 §3.3 的组策略）：

```powershell
dxdiag /t C:\dxdiag.txt
notepad C:\dxdiag.txt
```

看 `Display Devices` 段：

| 字段             | 期望                                                                     |
| ---------------- | ------------------------------------------------------------------------ |
| `Card name`      | Intel Arc / Intel Graphics（**不是** `Microsoft Basic Display Adapter`） |
| `Driver Version` | 与 §3.2 选定的版本一致                                                   |
| `Feature Levels` | 至少 `12_1`（缺 D3D12 说明驱动没真正接管）                               |
| `Driver Model`   | `WDDM 3.x`                                                               |

**决定性验证**——dxdiag 只证明驱动装了，不证明 3D 能用。跑一条真实负载：

```powershell
# 1) 设备与驱动版本快照
Get-CimInstance Win32_VideoController | Select Name,DriverVersion,AdapterRAM

# 2) 打开 Edge 的 GPU 诊断页，看 Graphics Feature Status 是否全绿，
#    以及 ANGLE / GL_RENDERER 一行是否出现 Intel 字样（不应是 Microsoft Basic Render Driver）
#    edge://gpu
```

`edge://gpu` 里出现 `ANGLE (Intel, ...)` 且 WebGL/WebGL2 为 `Hardware accelerated`，才算「渲染走 VF」这条成立。若显示的是 SwiftShader / Basic Render，说明仍在软件渲染。

## 四、客户端工具的 Guix 可用性

全部**主频道或已启用频道已有包**，无需自建。

| 包                     | 版本            | 频道 / 位置                            | 判定                            |
| ---------------------- | --------------- | -------------------------------------- | ------------------------------- |
| `looking-glass-client` | B7              | gnu（`video.scm`）                     | ✅ 主频道                       |
| `kvmfr-linux-module`   | B7              | gnu（`video.scm:4763`）                | ✅ 主频道（内核模块，宿主侧用） |
| `moonlight-qt`         | 6.1.0           | gnu（`games.scm:8228`）                | ✅ 主频道                       |
| `sunshine-bin`         | 2026.914.233613 | **jeans**（`packages/tools.scm:1117`） | ✅ 用户频道已有                 |

（`guix show` 实测，2026-11-16。注意包名是 `moonlight-qt` 不是 `moonlight`，是 `sunshine-bin` 不是 `sunshine`。）

### 4.1 LookingGlass 路线（推荐）

理由：读 guest 帧缓冲，不依赖编码器，延迟与画质最接近直通原生。代价是需要宿主侧 kvmfr 模块 + ivshmem 大页。

组件对齐关系（[looking-glass.io/downloads](https://looking-glass.io/downloads)）：

| 侧               | 组件                   | 版本                                                                                 |
| ---------------- | ---------------------- | ------------------------------------------------------------------------------------ |
| 宿主（Guix）     | `looking-glass-client` | **B7**（与 stable 一致，2025-03-06，commit `27fe47cb`）                              |
| 宿主（Guix）     | `kvmfr-linux-module`   | B7                                                                                   |
| Guest（Windows） | Looking Glass Host     | **必须同为 B7** → [Windows Host 下载](https://looking-glass.io/artifact/stable/host) |

版本必须成对。**推断（未验证）**：B8 起下载页多出独立的 "Windows IDD" 产物，与 B7 只有 "Windows Host" 的形态不同，架构大概率已从 ivshmem 转向 IDD；混搭 B8 客户端 + B7 host 不成立。

宿主侧已落地在 `source/config.org`：

| 配置项                    | 内容                                                                                                               |
| ------------------------- | ------------------------------------------------------------------------------------------------------------------ |
| `kernel-loadable-modules` | 加 `kvmfr-linux-module`，由 `package-for-kernel` 绑到本机 `linux-cachyos`                                          |
| 内核模块服务              | 开机 `modprobe kvmfr`；`/etc/modprobe.d/kvmfr.conf` 设 `static_size_mb=128`                                        |
| udev 规则                 | `99-kvmfr.rules`：`/dev/kvmfr0` 属组 `kvm`、`MODE=0660`                                                            |
| QEMU 运行身份             | Guix 的 `libvirt` 包编译期固定 `-Dqemu_user=nobody -Dqemu_group=kvm`，特权 `libvirtd` 下 QEMU 以 `nobody:kvm` 运行 |
| qemu.conf                 | 由 `extra-special-file` 装到 `/etc/libvirt/qemu.conf`，内容只有 `cgroup_device_acl`（含 `/dev/kvmfr0`）            |
| home profile              | 装 `looking-glass-client` B7                                                                                       |

`/dev/kvmfr0` 的属组必须与 QEMU 的运行组一致。Guix 的 `libvirt` 在编译期就把 `qemu_user` / `qemu_group` 定为 `nobody` / `kvm`（`gnu/packages/virtualization.scm`），特权 `libvirtd` 启动 QEMU 子进程时据此降权，等价于 NixOS 的 `virtualisation.libvirtd.qemu.runAsRoot = false`。所以设备归 `kvm` 组即可，QEMU 与登录用户都能读写，不需要额外建组，也不需要 `chown`。

`cgroup_device_acl` 是另一道独立的门。libvirt 用 cgroup 设备白名单限制 QEMU 能打开的设备，默认列表不含 `/dev/kvmfr0`，漏掉会报 `Operation not permitted`。该文件由 `special-files-service-type` 装进 `/etc/libvirt/qemu.conf`：`/etc/libvirt` 是 Btrfs 持久子卷，`etc-service-type` 会尝试软链整个目录而撞上挂载点（导致 activation 失败、init 崩溃），`special-files-service-type` 走单文件 rename，不碰目录本身。

`static_size_mb=128` 与 QEMU 侧 `size=128M` 必须一致，改一侧要同步另一侧。rebuild 后用 `ls -l /dev/kvmfr0` 确认属组是 `kvm`。

guest 侧与 QEMU 侧的对接点：

- QEMU 侧 ivshmem 共享内存设备。libvirt 只能通过 `qemu:commandline` 注入，参考实现：
  ```xml
  <qemu:commandline>
    <qemu:arg value='-device'/><qemu:arg value='ivshmem-plain,memdev=ivshmem'/>
    <qemu:arg value='-object'/>
    <qemu:arg value='memory-backend-file,id=ivshmem,share=on,mem-path=/dev/kvmfr0,size=128M'/>
  </qemu:commandline>
  ```
  （来自 [resiliencer 的 libvirt-win11.xml](https://github.com/resiliencer/i915-sriov-dkms/blob/master/configs/02-libvirt-qemu/libvirt-win11.xml)，实战验证过的完整 XML 可作整体参考。注意 `<domain>` 根元素上得有 `xmlns:qemu='http://libvirt.org/schemas/domain/qemu/1.0'` 声明，否则 `virsh define` 会报 unbound prefix。）
- guest 内装 Looking Glass Host（它会带 ivshmem 驱动），并需要一个虚拟显示器：上游做法是 [IddSampleDriver](https://github.com/ge9/IddSampleDriver)，配置文件固定在 `C:\IddSampleDriver\option.txt`。

显示链路的顺序（resiliencer 的流程，务实且避坑）：

1. 装系统阶段保留 QXL/其它模拟显卡 + RDP 能用。
2. 装 IddSampleDriver（虚拟显示器）→ 在 RDP 里确认有第二块虚拟屏。
3. 加 VF + romfile → 装 Intel 驱动 → 重启。
4. 装 Looking Glass Host（B7）。
5. 宿主侧 `modprobe kvmfr static_size_mb=128`，确认 `/dev/kvmfr0` 存在且 qemu 有权读写。
6. 确认一切正常后**才**移除模拟显卡。
7. 从 RDP 切到 `looking-glass-client`。

### 4.2 Sunshine / Moonlight 路线（备选）

`moonlight-qt`（宿主）+ `sunshine-bin`（guest）。**注意：宿主跑的是 Moonlight 客户端，Sunshine 服务端要装在 Windows guest 里**，`guix install sunshine-bin` 装的是 Linux 版，不是这里需要的。

guest 侧直接用 [LizardByte 的 Windows 安装包](https://github.com/LizardByte/Sunshine/releases)，Guix 的 `sunshine-bin` 不参与。

> **风险（未实测）**：Sunshine 依赖硬件编码器（QSV/VA-API/NVENC）。VF 上媒体引擎的可用性有历史问题——[issue #90](https://github.com/strongtz/i915-sriov-dkms/issues/90)（12600 + Win11）报告 QSV 编码 `hb_qsv_wait_on_sync failed (-17)`，但同一用户在 **Win10 LTSC 上 Sunshine 编码正常**，Ubuntu guest 也正常。说明是 Windows 驱动版本/平台组合问题，不是 VF 缺引擎。**走这条路之前先做一次编码实测**：OBS 里选 QSV (H.264) 录 30 秒，或看 Sunshine 日志里的 `Encoder` 字段是否解出 `qsv`。
>
> 若 QSV 不可用，Sunshine 会退回 CPU 编码（x264），1080p60 游戏串流需要相当强的 vCPU 分配，帧率测试的可信度会打折扣。**这种情况下选 LookingGlass。**

### 4.3 路线取舍

| 维度              | LookingGlass B7              | Sunshine + Moonlight |
| ----------------- | ---------------------------- | -------------------- |
| 依赖 guest 编码器 | 否                           | 是（QSV 可用性存疑） |
| 延迟              | 最低（共享内存 DMA）         | 中（网络 + 编码）    |
| 宿主侧配置量      | 大（kvmfr + ivshmem + 大页） | 极小                 |
| 远程可用          | 否（同机）                   | 是                   |
| 帧率测试可信度    | 高                           | 中                   |

游戏测试优先 **LookingGlass**；Sunshine 作为"远程看画面 / 快速确认渲染正常"的辅助通道。

## 五、故障与回退

### 5.1 黑屏 / 开不了机（宿主侧）

症状：加了 dkms 模块后宿主启动黑屏或卡住。上游给的救援方式是**在内核命令行上加 `module_blacklist=i915,xe`**（[README 的 Generic Troubleshooting](https://github.com/strongtz/i915-sriov-dkms#generic-troubleshooting)）：

- GRUB：启动菜单选中条目按 `e`，在 `linux` 行末尾追加 ` module_blacklist=i915,xe`，`F10` 或 `Ctrl+X` 启动。
- 进去后看 `dmesg | grep -i i915`、`journalctl -b -1` 定位。

Guix 的持久化写法是在 `source/config.org` 的 `kernel-arguments` 里加——**这属宿主侧配置，由 Lead 改**，本文不越界。临时救援只改 GRUB 命令行，不动配置。

### 5.2 VF 残留清理

`virsh destroy` / VM 异常退出后，VF 可能仍被 qemu 占着，下次启动报 `device is in use`。清理顺序：

```bash
# 1) 确认没有残留 qemu 进程占着 VF
ps -ef | grep qemu-system
sudo fuser -v /dev/vfio/*        # 看是否有进程持有 vfio 组

# 2) 看 VF 当前绑在谁身上
for f in 1 2 3 4 5 6 7; do
  d=0000:00:02.$f
  [ -e /sys/bus/pci/devices/$d ] && echo "$d -> $(basename $(readlink /sys/bus/pci/devices/$d/driver) 2>/dev/null)"
done

# 3) 把 VF 从 vfio-pci 解绑（回到无驱动状态）
echo 0000:00:02.1 | sudo tee /sys/bus/pci/drivers/vfio-pci/unbind

# 4) 彻底收回 VF（必须先确保没有 VM 在用）
echo 0 | sudo tee /sys/bus/pci/devices/0000:00:02.0/sriov_numvfs
cat /sys/bus/pci/devices/0000:00:02.0/sriov_numvfs   # 应为 0

# 5) 重新创建
echo 7 | sudo tee /sys/bus/pci/devices/0000:00:02.0/sriov_numvfs
```

常见坑：`echo 0 > sriov_numvfs` 在 VF 仍被 vfio-pci 绑定时会失败（`Device or resource busy`）。顺序必须是「VM 停 → 解绑 → 置 0」。

### 5.3 vfio 绑定失败的排查顺序

按这个顺序查，每一步都能独立判定：

| #   | 检查                     | 命令                                                           | 期望 / 失败含义                                                                                      |
| --- | ------------------------ | -------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| 1   | VF 是否存在              | `lspci -nn -s 00:02`                                           | 只有 `00:02.0` → `sriov_numvfs` 没写成功，回到 §2.5                                                  |
| 2   | PF 是否在 SR-IOV PF 模式 | `dmesg \| grep -i "SR-IOV PF"`                                 | 出现 `Running in SR-IOV PF mode`；没有 → `i915.max_vfs` 没生效（宿主侧）                             |
| 3   | VF 的 device id          | `cat /sys/bus/pci/devices/0000:00:02.0/sriov_vf_device`        | `7d55`；udev 规则里若写成别值就绑不上                                                                |
| 4   | VF 当前驱动              | `lspci -nnk -s 00:02`                                          | 期望 `vfio-pci`；若仍是 `i915` → udev 规则没匹配或没重载                                             |
| 5   | vfio-pci 模块            | `lsmod \| grep vfio`                                           | `vfio_pci`、`vfio_iommu_type1` 都在；缺 → 模块进 initrd/配置的问题（宿主侧）                         |
| 6   | IOMMU 是否真的开了       | `dmesg \| grep -i -E "DMAR\|IOMMU enabled"`                    | 有 DMAR 表与启用记录；缺 → 宿主内核参数未生效，见上游 README 的 Required Kernel Parameters（宿主侧） |
| 7   | libvirt 能否看到该设备   | `virsh nodedev-list --cap pci \| grep pci_0000_00_02`          | 列出 `pci_0000_00_02_1` 等；没有 → libvirt 权限或设备未就绪                                          |
| 8   | 手动 detach 是否成功     | `virsh nodedev-detach pci_0000_00_02_1`                        | 无输出即成功；报错则设备仍被宿主驱动占用（回到第 4 步）或 libvirt 无权限                             |
| 9   | VM 启动日志              | `journalctl -u libvirtd -n 50` / `virsh start win11 --console` | 看 `Cannot read device rom`（romfile 路径问题）或 `failed to set iommu`                              |

第 9 步的两个常见输出：

- `vfio-pci: Cannot read device rom at ...` → 见 §1.4，不是致命错误，但大概率 Code 43。检查 `<rom file=...>` 路径与权限（§2.6）。
- `vfio: Error getting ROM info` / `VFIO_MAP_DMA failed` → VF 的 DMA 映射问题，与[issue #359](https://github.com/strongtz/i915-sriov-dkms/issues/359)（Arrow Lake 同类）方向一致，属宿主内核/模块层。

### 5.4 回退到「不直通」的干净状态

按顺序做，每步都可独立回滚：

```bash
# 1) 停 VM 并移除 hostdev（或直接用旧 XML 重新 define）
virsh destroy win11
virsh dumpxml win11 > /tmp/win11-with-vf.xml   # 先留档
# 编辑后重新 define：把 <hostdev> 与 <video><model type='none'/> 去掉

# 2) 解绑并收回 VF（同 §5.2）
echo 0 | sudo tee /sys/bus/pci/devices/0000:00:02.0/sriov_numvfs

# 3) 确认宿主图形恢复正常
ls /dev/dri/                    # card1 + renderD128 回来
lsmod | grep -E '^i915'         # PF 仍由 i915 驱动

# 4) 若要连 dkms 模块一起撤（宿主侧，需 Lead 配合）
#    module_blacklist=i915,xe 临时启动，然后按发行版流程卸载 dkms 包
```

保留 `/tmp/win11-with-vf.xml` 是为了能原样恢复——`virsh define` 直接吃这个文件。

## 验证清单

按顺序勾，任一不通过就停下按对应章节排查：

- [ ] `lspci -nnk -s 00:02` 显示 7 个 VF，全部 `Kernel driver in use: vfio-pci`（§2.5、§5.3）
- [ ] `ls /dev/dri/` 只有宿主自己的节点（card1、renderD128），没有 `renderD129+`（§2.4）
- [ ] romfile 存在、哈希匹配、qemu 用户可读（§1.1、§2.6）
- [ ] `virsh start` 无 `Cannot read device rom` 报错（§5.3 第 9 步）
- [ ] guest 设备管理器里 Intel 显卡无感叹号（§3.5）
- [ ] `dxdiag` 的 `Card name` 是 Intel，`Feature Levels` ≥ `12_1`，`Driver Model` 是 WDDM（§3.5）
- [ ] `edge://gpu` 显示 `ANGLE (Intel, ...)` 且 WebGL 为硬件加速（§3.5）
- [ ] RDP 会话里 GPU 参与渲染（组策略 `bEnumerateHWBeforeSW=1` 生效，§3.3）
- [ ] 游戏或 3D 负载下 `dxdiag`/任务管理器能看到该 GPU 的 3D 占用率上升
- [ ] 显示通道打通：LookingGlass B7 客户端出画面，或 Sunshine 日志确认编码器可用（§4）

## 明确未验证的部分

诚实标注，避免把推断当结论用：

1. **本机从未创建过 VF**（`sriov_numvfs=0`，写 sysfs 需 root，超出本次会话权限）。§2.5 之后的全部宿主侧状态都是按上游文档与 QEMU 源码推导，没有在本机跑通一次完整直通。
2. **`ARL_MTL_GOPv22_igd.rom` 未在 MTL 笔记本上实测**。它是社区按平台预提取的，有 issue #426 报告"用了也照样 Code 43"——但那例同时带着 `x-vga=1`，不能归因于 ROM。
3. **§3.4 的绕过清单是推理，不是验证过的配方**。MTL + libvirt + Win11 目前没有任何公开的成功配置。
4. **Sunshine 的 QSV 编码在 MTL VF 上是否可用未测**。历史报告（ADL）显示 Win10 可以、Win11 有 bug，MTL 无数据。
5. **LookingGlass B7 + MTL VF 未测**。现有成功案例集中在 ADL/RPL。
6. **笔记本固件能否提取出 GOP 未验证**。§1.2 的 flashrom 路径在笔记本上大概率被写保护挡住，只是没在本机试。

## 参考

上游与源码：

- [strongtz/i915-sriov-dkms](https://github.com/strongtz/i915-sriov-dkms) · [install-windows-guest.md](https://github.com/strongtz/i915-sriov-dkms/blob/master/docs/install-windows-guest.md) · [block-vfs.md](https://github.com/strongtz/i915-sriov-dkms/blob/master/docs/block-vfs.md)
- [QEMU dd69d84：legacy 模式限制到 Gen6–Gen9](https://github.com/qemu/qemu/commit/dd69d846046f697863ebbd18f9a3544d36720476) · [docs/igd-assign.txt](https://gitlab.com/qemu-project/qemu/-/blob/master/docs/igd-assign.txt) · [hw/vfio/pci.c](https://github.com/qemu/qemu/blob/master/hw/vfio/pci.c) · [hw/vfio/igd.c](https://github.com/qemu/qemu/blob/master/hw/vfio/igd.c)
- [libvirt Domain XML format](https://libvirt.org/formatdomain.html#host-device-assignment)

ROM 与实战配置：

- [LongQT-sea/intel-igpu-passthru](https://github.com/LongQT-sea/intel-igpu-passthru) · [release v0.1（含哈希）](https://github.com/LongQT-sea/intel-igpu-passthru/releases/tag/v0.1)
- [resiliencer/i915-sriov-dkms（libvirt + LookingGlass 完整实战）](https://github.com/resiliencer/i915-sriov-dkms)

Issue 追踪：

- [#426 Error 43 in Windows 11 with Intel Meteor Lake（OPEN）](https://github.com/strongtz/i915-sriov-dkms/issues/426)
- [#335 Windows Guest - Error 43（CLOSED，含 VBS 结论）](https://github.com/strongtz/i915-sriov-dkms/issues/335)
- [#8 Which Windows guest driver to use（vendor_id / managed=no）](https://github.com/strongtz/i915-sriov-dkms/issues/8)
- [#498 CCS 为何不再默认开启（Xe_LP 平台范围）](https://github.com/strongtz/i915-sriov-dkms/issues/498)
- [#378 Windows guest 驱动安装更新建议](https://github.com/strongtz/i915-sriov-dkms/issues/378)
- [#90 VF 上 QSV 编码不可用（Win11 vs Win10 差异）](https://github.com/strongtz/i915-sriov-dkms/issues/90)
- [IGCIT #1394（Code 43 的驱动侧根因分析）](https://github.com/IGCIT/Intel-GPU-Community-Issue-Tracker-IGCIT/issues/1394)

客户端与 Windows 侧：

- [Looking Glass 下载（B7 stable / B8-rc1）](https://looking-glass.io/downloads)
- [组策略 TS_DX_USE_FULL_HWGPU](https://gpsearch.extrememanual.net/en/computer/WindowsComponents/TS_GP_NODE/TS_TERMINAL_SERVER/TS_SESSIONS/TS_DX_USE_FULL_HWGPU)
- [关 VBS 教程（Tom's Hardware）](https://www.tomshardware.com/how-to/disable-vbs-windows-11)
- [Intel Driver & Support Assistant](https://www.intel.com/content/www/us/en/support/detect.html)
