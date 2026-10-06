# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  efitools,
  hwdetect,
  plymouth,
  check,
  ...
}:
(check "plymouth/selects-plymouth-for-system-manager"
  (lib.elem "plymouth" plymouth.nixboot.systemdBoot.archPackages)
  "packages: ${builtins.toJSON plymouth.nixboot.systemdBoot.archPackages}"
)

# Harder than efitools' and hwdetect's version of this test, because the package is not inert:
# its own `.wants` symlinks put plymouth-start.service into sysinit.target and the quit units
# into multi-user.target on arrival. A boot chain that acquired that by declaring kernels
# would be changing the stage-2 unit graph of every host on this backend.
