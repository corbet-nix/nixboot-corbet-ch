# SPDX-License-Identifier: MIT OR Apache-2.0
{
  pkgs,
  lib,
  check,
  evalFor,
  cfg-remoteunlock-tpm2,
  ...
}:
let
  creds = initrd: "${initrd.systemd.package}/bin/systemd-creds";
  failedMessages =
    package:
    map (a: a.message) (
      lib.filter (a: !a.assertion)
        (evalFor {
          nixboot.remoteUnlock.enable = true;
          nixboot.remoteUnlock.authorizedKeys = [ "ssh-ed25519 AAAAfake test@example" ];
          nixboot.secureBoot.enable = true;
          nixboot.loader.program = "lanzaboote";
          nixboot.secureBoot.pkiBundle = "/nix/lanzaboote/pki";
          boot.initrd.systemd.package = package;
        }).assertions
    );
  refusesVersion =
    version:
    lib.any (lib.hasInfix "systemd 259") (failedMessages (pkgs.systemd // { inherit version; }));

  initrd = cfg-remoteunlock-tpm2.boot.initrd;
  sshd = initrd.systemd.services.sshd.serviceConfig;
in
# What the condition does with real credentials is proved in checks/ssh-credential-states.nix. Here: it is the
# initrd's own systemd-creds, the initrd carries it, the plaintext goes nowhere, and a systemd that does not know
# --refuse-null is turned down at evaluation instead of switching remote unlock off without a word.
(check "remoteunlock/initrd-refuses-a-key-that-was-never-sealed" (
  lib.any (
    condition:
    lib.hasPrefix "${creds initrd} --refuse-null " condition
    && lib.hasSuffix " decrypt /run/credentials/@encrypted/nixboot-initrd-hostkey /dev/null" condition
  ) (lib.toList sshd.ExecCondition)
  && lib.any (entry: toString entry.source == creds initrd) initrd.systemd.storePaths
  && refusesVersion "258.2"
  && !(refusesVersion "259")
) "ExecCondition: ${builtins.toJSON sshd.ExecCondition}")
