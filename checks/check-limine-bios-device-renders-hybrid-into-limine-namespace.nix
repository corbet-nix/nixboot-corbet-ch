# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-limine-hybrid, ... }:
(check "limine/bios-device-renders-hybrid-into-limine-namespace"
  (
    cfg-limine-hybrid.boot.loader.limine.biosSupport == true
    && cfg-limine-hybrid.boot.loader.limine.efiSupport == true
    && cfg-limine-hybrid.boot.loader.limine.biosDevice == "/dev/sda"
    && cfg-limine-hybrid.boot.loader.limine.partitionIndex == 1
    && cfg-limine-hybrid.boot.loader.limine.efiInstallAsRemovable == true
    && cfg-limine-hybrid.boot.loader.grub.enable == false
  )
  "biosSupport: ${builtins.toJSON cfg-limine-hybrid.boot.loader.limine.biosSupport}, efiSupport: ${builtins.toJSON cfg-limine-hybrid.boot.loader.limine.efiSupport}, biosDevice: ${builtins.toJSON cfg-limine-hybrid.boot.loader.limine.biosDevice}, partitionIndex: ${builtins.toJSON cfg-limine-hybrid.boot.loader.limine.partitionIndex}, efiInstallAsRemovable: ${builtins.toJSON cfg-limine-hybrid.boot.loader.limine.efiInstallAsRemovable}"
)

# The fixture races host-level `mkDefault false` for both biosSupport and efiSupport against
# nixboot's `mkOverride 500` writes, so this only stays green while the writes really win.
