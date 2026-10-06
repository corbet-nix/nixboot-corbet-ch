# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  declared,
  hwdetect,
  check,
  ...
}:
(check "tools/hwdetect-is-not-installed-by-the-backend-alone" (
  !(lib.elem "hwdetect" declared.nixboot.systemdBoot.archPackages)
) "packages: ${builtins.toJSON declared.nixboot.systemdBoot.archPackages}")
