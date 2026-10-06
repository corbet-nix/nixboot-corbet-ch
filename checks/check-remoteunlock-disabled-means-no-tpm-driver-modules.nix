# SPDX-License-Identifier: MIT OR Apache-2.0
{
  nixpkgs,
  lib,
  check,
  cfg-remoteunlock-disabled,
  ...
}:
(check "remoteunlock/disabled-means-no-tpm-driver-modules"
  (
    let
      mods = cfg-remoteunlock-disabled.boot.initrd.availableKernelModules;
    in
    !(lib.elem "tpm_crb" mods) && !(lib.elem "tpm_tis" mods)
  )
  "boot.initrd.availableKernelModules: ${builtins.toJSON cfg-remoteunlock-disabled.boot.initrd.availableKernelModules}"
)

# --- remoteUnlock requires boot.initrd.systemd.enable. The NIC/DHCP block writes
# boot.initrd.systemd.network.enable = true unconditionally, which nixpkgs' own
# resolved.nix then refuses outside systemd stage 1 -----------------------------
