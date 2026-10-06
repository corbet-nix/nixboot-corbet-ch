# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-remoteunlock-tpm2,
  ...
}:
(check "remoteunlock/enable-adds-tpm-driver-modules"
  (
    let
      mods = cfg-remoteunlock-tpm2.boot.initrd.availableKernelModules;
    in
    lib.elem "tpm_crb" mods && lib.elem "tpm_tis" mods
  )
  "boot.initrd.availableKernelModules: ${builtins.toJSON cfg-remoteunlock-tpm2.boot.initrd.availableKernelModules}"
)
