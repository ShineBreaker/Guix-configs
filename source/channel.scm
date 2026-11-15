;;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;;
;;; SPDX-License-Identifier: MIT

(append (list (channel
               (inherit (car %default-channels))
               (branch "master"))

              (channel
               (name 'bluebox)
               (branch "main")
               (url "https://codeberg.org/lapislazuli/bluebox")
               (introduction
                (make-channel-introduction
                 "63350484aaacc362aea28fb14236019fced4050f"
                 (openpgp-fingerprint
                  "5132 3571 CEED 988F 52FC 467C 6F98 DBF3 EA7F 4B37"))))
              (channel
               (name 'jeans)
               (branch "main")
               (url "https://github.com/ShineBreaker/jeans.git")
               (introduction
                (make-channel-introduction
                 "35d1811c26daf2c132880fe304149b1363064a79"
                 (openpgp-fingerprint
                  "6271 1D5E 9CCD EC69 07CA  DBF8 8637 1322 2257 1907"))))
              (channel
               (name 'nonguix)
               (branch "master")
               (url "https://gitlab.com/nonguix/nonguix")
               (introduction
                (make-channel-introduction
                 "897c1a470da759236cc11798f4e0a5f7d4d59fbc"
                 (openpgp-fingerprint
                  "2A39 3FFF 68F4 EF7A 3D29  12AF 6F51 20A0 22FB B2D5"))))
              (channel
                      (name 'nosd)
                      (url "https://github.com/nosDshell/nosd-pkgs")
                      (branch "main")
                      (introduction
                       (make-channel-introduction
                        "ffed3941b88829b250a67ce6f8ff0fc6c5d189a0"
                        (openpgp-fingerprint
                         "62711D5E9CCDEC6907CADBF88637132222571907"))))
              (channel
               (name 'rosenthal)
               (url "https://codeberg.org/hako/rosenthal.git")
               (branch "trunk")
               (introduction
                (make-channel-introduction
                 "7677db76330121a901604dfbad19077893865f35"
                 (openpgp-fingerprint
                  "13E7 6CD6 E649 C28C 3385  4DF5 5E5A A665 6149 17F7")))))

        %default-channels)
