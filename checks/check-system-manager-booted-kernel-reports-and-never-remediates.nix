# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  declared,
  check,
  bootedKernelUnit,
  ...
}:
(check "booted-kernel/reports-and-never-remediates" (
  # Prose may say "reboot"; this script must never CALL anything that acts. No systemctl, no
  # pacman, no depmod/modprobe, no restoring a module tree -- nixnet's OWN-2 line, applied
  # here: a layer that acts on its own judgement destroys the evidence underneath it.
  !(lib.hasInfix "systemctl" declared.systemd.services.${bootedKernelUnit}.script)
  && !(lib.hasInfix "pacman" declared.systemd.services.${bootedKernelUnit}.script)
  && !(lib.hasInfix "depmod" declared.systemd.services.${bootedKernelUnit}.script)
  && !(lib.hasInfix "modprobe" declared.systemd.services.${bootedKernelUnit}.script)
) "the booted-kernel guard gained a remediation verb; it reports and stops there")
