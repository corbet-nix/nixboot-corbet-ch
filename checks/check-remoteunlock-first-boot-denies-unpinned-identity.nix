# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-remoteunlock-tpm2,
  ...
}:
(check "remoteunlock/first-boot-denies-unpinned-identity" (
  !lib.hasInfix "nixboot_initrd_ephemeral" cfg-remoteunlock-tpm2.boot.initrd.network.ssh.extraConfig
  && cfg-remoteunlock-tpm2.boot.initrd.systemd.services.sshd.preStart == ""
  && lib.any (lib.hasInfix "test -s %d/nixboot-initrd-hostkey") (
    lib.toList cfg-remoteunlock-tpm2.boot.initrd.systemd.services.sshd.serviceConfig.ExecCondition
  )
) "the TPM path unexpectedly rendered an unpinned host-key fallback")
