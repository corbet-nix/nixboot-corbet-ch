# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  evalFor,
  check,
  ...
}:
(check "media-usb/default-off-adds-nothing"
  (
    let
      cfg = evalFor { }; # nixboot.enable = true (fixture default), media.usb.enable at its own default (false)
    in
    !(lib.elem "usb_storage" cfg.boot.initrd.availableKernelModules)
  )
  "boot.initrd.availableKernelModules unexpectedly carries usb_storage with media.usb.enable left at its default"
)
