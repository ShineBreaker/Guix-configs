;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/boot.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (rosenthal bootloader limine)
             (gnu bootloader)
             (jeans services secure-boot))

;; Limine 引导
;; rosenthal 的 Limine 方案：UKI 由 systemd-stub 打包，Limine 只管世代菜单，LUKS 交 initrd 解密
(define %system-bootloader
  (bootloader-configuration
    (bootloader (signed-limine-bootloader limine-efi-removable-bootloader))
    (targets '("/efi"))))
