# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-limine, ... }:
(check "limine/bios-support-stays-off-without-bios-device"
  (
    cfg-limine.boot.loader.limine.biosSupport == false
    && cfg-limine.boot.loader.limine.efiSupport == true
    && cfg-limine.boot.loader.limine.biosDevice == "nodev"
  )
  "biosSupport: ${builtins.toJSON cfg-limine.boot.loader.limine.biosSupport}, efiSupport: ${builtins.toJSON cfg-limine.boot.loader.limine.efiSupport}, biosDevice: ${builtins.toJSON cfg-limine.boot.loader.limine.biosDevice}"
)
