# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  declared,
  check,
  ...
}:
(check "declared/native-package-selection-is-complete" (lib.all
  (package: lib.elem package declared.nixboot.systemdBoot.archPackages)
  [
    "mkinitcpio"
    "systemd-ukify"
    "efibootmgr"
    "linux-firmware"
    "linux-cachyos"
    "linux-cachyos-headers"
    "linux-cachyos-lts"
    "linux-cachyos-lts-headers"
  ]
) "packages: ${builtins.toJSON declared.nixboot.systemdBoot.archPackages}")
