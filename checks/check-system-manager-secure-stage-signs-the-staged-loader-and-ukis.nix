# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  staged,
  stagedSecure,
  check,
  stage,
  ...
}:
(check "secure-stage/signs-the-staged-loader-and-ukis" (
  lib.hasInfix "loader_output=\"$esp/EFI/systemd/systemd-bootx64.efi\""
    stagedSecure.systemd.services.${stage}.script
  &&
    lib.hasInfix "/usr/bin/sbctl --config \"$sbctl_config\" sign -s \"$loader_output\""
      stagedSecure.systemd.services.${stage}.script
  &&
    lib.hasInfix "/usr/bin/sbctl --config \"$sbctl_config\" sign -s \"$output\""
      stagedSecure.systemd.services.${stage}.script
) "secure stage does not sign every staged EFI artifact through the runtime sbctl configuration")
