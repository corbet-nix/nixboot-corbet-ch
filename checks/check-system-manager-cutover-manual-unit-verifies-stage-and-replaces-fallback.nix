# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  cutover,
  check,
  cutoverUnit,
  ...
}:
(check "cutover/manual-unit-verifies-stage-and-replaces-fallback" (
  cutover.systemd.services ? "${cutoverUnit}"
  && !(cutover.systemd.services.${cutoverUnit} ? "wantedBy")
  &&
    lib.hasInfix "restart nixboot-systemd-boot-verify.service"
      cutover.systemd.services.${cutoverUnit}.script
  && lib.hasInfix "--variables=yes" cutover.systemd.services.${cutoverUnit}.script
  && lib.hasInfix "--efi-boot-option-description" cutover.systemd.services.${cutoverUnit}.script
  && lib.hasInfix "EFI/BOOT/BOOTX64.EFI" cutover.systemd.services.${cutoverUnit}.script
) "final cutover unit is missing a manual verification or firmware/fallback gate")
