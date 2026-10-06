# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-limine, ... }:
(check "limine/efiVariables-removable-leaves-limine-efiInstallAsRemovable-default-true"
  (
    cfg-limine.boot.loader.efi.canTouchEfiVariables == false
    && cfg-limine.boot.loader.limine.efiInstallAsRemovable == true
  )
  "canTouchEfiVariables: ${builtins.toJSON cfg-limine.boot.loader.efi.canTouchEfiVariables}, efiInstallAsRemovable: ${builtins.toJSON cfg-limine.boot.loader.limine.efiInstallAsRemovable}"
)
