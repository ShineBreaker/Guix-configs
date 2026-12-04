;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT
;; lib/system/boot.scm（由 docs/migration/split 从 tangle 产物逐字节切出）

(use-modules (rosenthal bootloader limine)
             (gnu bootloader))

(define %system-bootloader
  (bootloader-configuration
                (bootloader limine-efi-removable-bootloader)
                (targets '("/efi"))))
