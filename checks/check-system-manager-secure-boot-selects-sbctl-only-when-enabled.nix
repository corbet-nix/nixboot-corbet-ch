# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  base,
  declared,
  staged,
  stagedSecure,
  check,
  stage,
  ...
}:
(check "secure-boot/selects-sbctl-only-when-enabled"
  (
    !(lib.elem "sbctl" declared.nixboot.systemdBoot.archPackages)
    && lib.elem "sbctl" stagedSecure.nixboot.systemdBoot.archPackages
    &&
      lib.hasInfix ''[ "$secure_boot" != yes ] || required_commands+=(/usr/bin/sbctl)''
        staged.systemd.services.${stage}.script
  )
  "non-secure hosts must not acquire sbctl's global mkinitcpio hook; secure hosts still require its binary"
)

# NixCPU owns microcode (CPU-keyed fact, vendor detection lives there); NixBoot cannot know
# the CPU vendor and must not re-declare the vendor package into its own archPackages, even
# though it reads nixcpu.packages.bootMicrocode.archPackage for the presence assertion below.
# This regression-tests the ownership boundary itself, not just that the base list is complete.
