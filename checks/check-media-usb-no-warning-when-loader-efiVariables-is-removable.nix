# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-media-usb-removable,
  ...
}:
(check "media-usb/no-warning-when-loader-efiVariables-is-removable" (
  !(lib.any (w: lib.hasInfix "media.usb.enable" w) cfg-media-usb-removable.warnings)
) "warnings: ${builtins.toJSON cfg-media-usb-removable.warnings}")

# --- limine: the knobs that DO carry over render into boot.loader.limine.*, never into
# boot.loader.systemd-boot.* -------------------------------------------------------------
