# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  declared,
  efitools,
  hwdetect,
  check,
  ...
}:
(check "tools/hwdetect-selects-hwdetect-for-system-manager"
  (lib.elem "hwdetect" hwdetect.nixboot.systemdBoot.archPackages)
  "packages: ${builtins.toJSON hwdetect.nixboot.systemdBoot.archPackages}"
)

# Its own decision, like efitools: a declared kernel set does not imply wanting the lister
# that audits it, and a tool that can also WRITE mkinitcpio.conf is not something to acquire
# by side effect of enabling the backend.
