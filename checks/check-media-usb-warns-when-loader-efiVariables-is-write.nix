# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-media-usb-mismatched-efi,
  ...
}:
(check "media-usb/warns-when-loader-efiVariables-is-write" (lib.any
  (w: lib.hasInfix "media.usb.enable" w && lib.hasInfix "loader.efiVariables" w)
  cfg-media-usb-mismatched-efi.warnings
) "warnings: ${builtins.toJSON cfg-media-usb-mismatched-efi.warnings}")
