# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  efitools,
  check,
  ...
}:
(check "tools/efitools-selects-efitools-for-system-manager"
  (lib.elem "efitools" efitools.nixboot.systemdBoot.archPackages)
  "packages: ${builtins.toJSON efitools.nixboot.systemdBoot.archPackages}"
)
