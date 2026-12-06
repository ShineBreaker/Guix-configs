;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/boot.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (rosenthal bootloader limine)
             (gnu bootloader))

;; Limine 引导
;; rosenthal 频道的 Limine 方案：构建时用 systemd-stub 把内核与 initrd 打包成 UEFI 固件可直接拉起的 UKI，Limine 只负责世代菜单。LUKS 解密交给内核 initrd 而不是引导器，全盘加密下的冷启动因此快得多。
(define %system-bootloader
  (bootloader-configuration
                (bootloader limine-efi-removable-bootloader)
                (targets '("/efi"))))
