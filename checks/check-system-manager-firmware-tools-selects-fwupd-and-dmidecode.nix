# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  firmwareTools,
  check,
  ...
}:
(check "firmware-tools/selects-fwupd-and-dmidecode" (
  lib.elem "fwupd" firmwareTools.nixboot.systemdBoot.archPackages
  && lib.elem "dmidecode" firmwareTools.nixboot.systemdBoot.archPackages
  &&
    firmwareTools.nixboot.firmware.packageNames == [
      "fwupd"
      "dmidecode"
    ]
) "packages: ${builtins.toJSON firmwareTools.nixboot.systemdBoot.archPackages}")
