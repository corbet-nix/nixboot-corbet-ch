# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  staged,
  check,
  stage,
  ...
}:
(check "stage/does-not-auto-start-or-overwrite-fallback" (
  !(staged.systemd.services.${stage} ? "wantedBy")
  && lib.hasInfix "does not write EFI/BOOT/BOOTX64.EFI" staged.systemd.services.${stage}.script
  && lib.hasInfix "does not touch NVRAM" staged.systemd.services.${stage}.script
) "stage script lost its explicit no-cutover guard")
