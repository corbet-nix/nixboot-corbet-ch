# SPDX-License-Identifier: MIT OR Apache-2.0
{
  pkgs,
  lib,
  check,
  pathNames,
  cfg-firmware-tools,
  ...
}:
(check "firmware-tools/selects-fwupd-and-dmidecode" (
  lib.elem pkgs.fwupd cfg-firmware-tools.environment.systemPackages
  && lib.elem pkgs.dmidecode cfg-firmware-tools.environment.systemPackages
  &&
    cfg-firmware-tools.nixboot.firmware.packageNames == [
      "fwupd"
      "dmidecode"
    ]
) "packages: ${builtins.toJSON (pathNames cfg-firmware-tools)}")

# --- checked offline image artifact -----------------------------------------------
