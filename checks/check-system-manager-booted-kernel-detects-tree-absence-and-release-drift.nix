# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  declared,
  check,
  bootedKernelUnit,
  ...
}:
(check "booted-kernel/detects-tree-absence-and-release-drift" (
  lib.hasInfix "/usr/lib/modules/$running" declared.systemd.services.${bootedKernelUnit}.script
  && lib.hasInfix "uname -r" declared.systemd.services.${bootedKernelUnit}.script
  # The second half must survive a module-preserving native hook: the tree is still there,
  # but the package that owns it has moved on and this host runs the older release.
  && lib.hasInfix "pkgbase" declared.systemd.services.${bootedKernelUnit}.script
  && lib.hasInfix "/run/nixboot/booted-kernel" declared.systemd.services.${bootedKernelUnit}.script
) "the guard lost one of its two conditions, or the readable status file it must leave behind")
