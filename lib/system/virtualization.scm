;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/virtualization.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (gnu system accounts)
             (guix gexp)
             (jeans services android)
             (gnu services containers)
             (gnu services virtualization))

;; 虚拟化
;; 配置 libvirt、rootless podman 与 waydroid 等系统级容器与虚拟化守护。
(define %system-virtualization-services
  (list
        ;; virbr0 设 192.168.10.1/24 并配专属 dnsmasq 发 DHCP
        (service libvirt-service-type
                 (libvirt-configuration (unix-sock-group "libvirt")))
        ;; 为用户分配 100000 起 65536 个从属 UID/GID 以便免 root 跑容器
        (service rootless-podman-service-type
                 (rootless-podman-configuration (pam-limits '())
                                                (subuids (list (subid-range (name
                                                                             username)
                                                                            (start
                                                                             100000)
                                                                            (count
                                                                             65536))))
                                                (subgids (list (subid-range (name
                                                                             username)
                                                                            (start
                                                                             100000)
                                                                            (count
                                                                             65536))))))
        (service virtlog-service-type)
        ;; 首次使用须手动 sudo waydroid init 下载镜像
        (service waydroid-service-type)
        (simple-service 'waydroid-gbinder etc-service-type
                        (list `("gbinder.d/waydroid.conf" ,(plain-file
                                                            "waydroid-gbinder.conf"
                                                            "[Protocol]
 /dev/binder = aidl2
 /dev/vndbinder = aidl2
 /dev/hwbinder = hidl
 
 [ServiceManager]
 /dev/binder = aidl2
 /dev/vndbinder = aidl2
 /dev/hwbinder = hidl
 "))))
        (extra-special-file "/etc/libvirt/qemu.conf"
                            (plain-file "libvirt-qemu.conf"
                             "cgroup_device_acl = [
   \"/dev/null\", \"/dev/full\", \"/dev/zero\",
   \"/dev/random\", \"/dev/urandom\",
   \"/dev/ptmx\", \"/dev/kvm\", \"/dev/kqemu\",
   \"/dev/rtc\", \"/dev/hpet\", \"/dev/vfio/vfio\",
   \"/dev/net/tun\", \"/dev/net/tap\",
   \"/dev/kvmfr0\"
 ]
 "))))

