# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  declared,
  check,
  ...
}:
(check "declared/nixboot-does-not-re-declare-nixcpus-microcode-package" (
  !(lib.elem "intel-ucode" declared.nixboot.systemdBoot.archPackages)
) "packages: ${builtins.toJSON declared.nixboot.systemdBoot.archPackages}")
