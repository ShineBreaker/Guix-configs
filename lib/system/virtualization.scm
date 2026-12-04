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

;; libvirtd 与 virtlogd 常驻，virbr0 为 192.168.10.1/24、专属 dnsmasq 发 DHCP；
;; rootless podman 给用户 100000 起 65536 个从属 UID/GID 以便免 root 跑容器；
;; waydroid 的系统守护、D-Bus 策略与 /etc/gbinder.d/waydroid.conf 由这里落盘，
;; 首次使用要手动 sudo waydroid init 下载镜像。
(define %system-virtualization-services
  (list (service libvirt-service-type
                    (libvirt-configuration (unix-sock-group "libvirt")))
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
                                                                                65536))))))))

(define %system-virtlog-service
  (list (service virtlog-service-type)))

(define %system-waydroid-services
  (list (service waydroid-service-type)
        (simple-service 'waydroid-gbinder etc-service-type
                           (list `("gbinder.d/waydroid.conf"
                                   ,(plain-file "waydroid-gbinder.conf"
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
