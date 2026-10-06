# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-media-usb-standalone,
  ...
}:
(check "media-usb/works-with-nixboot-enable-forced-off"
  (
    let
      mods = cfg-media-usb-standalone.boot.initrd.availableKernelModules;
    in
    lib.all (m: lib.elem m mods) [
      "usb_storage"
      "uas"
      "xhci_pci"
      "ehci_pci"
    ]
  )
  "boot.initrd.availableKernelModules: ${builtins.toJSON cfg-media-usb-standalone.boot.initrd.availableKernelModules}"
)
