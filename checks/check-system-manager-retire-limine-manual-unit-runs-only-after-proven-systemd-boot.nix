# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  retirement,
  check,
  retireLimineUnit,
  ...
}:
(check "retire-limine/manual-unit-runs-only-after-proven-systemd-boot" (
  retirement.systemd.services ? "${retireLimineUnit}"
  && !(retirement.systemd.services.${retireLimineUnit} ? "wantedBy")
  &&
    lib.elem "nixboot-systemd-boot-cutover.service"
      retirement.systemd.services.${retireLimineUnit}.after
  && lib.hasInfix "BootCurrent" retirement.systemd.services.${retireLimineUnit}.script
  && lib.hasInfix "BootOrder" retirement.systemd.services.${retireLimineUnit}.script
  &&
    lib.hasInfix "expected exactly one Limine EFI entry"
      retirement.systemd.services.${retireLimineUnit}.script
  &&
    lib.hasInfix "pacman -Rns --noconfirm --nosave"
      retirement.systemd.services.${retireLimineUnit}.script
  && lib.hasInfix "90-mkinitcpio-install.hook" retirement.systemd.services.${retireLimineUnit}.script
  && lib.hasInfix "zz-sbctl.hook" retirement.systemd.services.${retireLimineUnit}.script
  && lib.hasInfix "/usr/bin/cmp" retirement.systemd.services.${retireLimineUnit}.script
  && lib.hasInfix "/usr/bin/ln" retirement.systemd.services.${retireLimineUnit}.script
  && lib.hasInfix "overlaps protected path" retirement.systemd.services.${retireLimineUnit}.script
) "Limine retirement lost its manual current-boot, NVRAM, package, or native-hook guard")
