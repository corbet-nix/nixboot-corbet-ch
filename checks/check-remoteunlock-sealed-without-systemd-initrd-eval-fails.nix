# SPDX-License-Identifier: MIT OR Apache-2.0
{
  nixpkgs,
  system,
  evalFailsBuild,
  check,
  ...
}:
(check "remoteunlock/sealed-without-systemd-initrd/eval-fails"
  (evalFailsBuild {
    nixboot.remoteUnlock.enable = true;
    nixboot.remoteUnlock.authorizedKeys = [ "ssh-ed25519 AAAAfake test@example" ];
    nixboot.secureBoot.enable = true;
    nixboot.loader.program = "lanzaboote";
    nixboot.secureBoot.pkiBundle = "/nix/lanzaboote/pki";
    # boot.initrd.systemd.enable EXPLICITLY false -- current nixpkgs defaults this
    # to true (systemd stage-1 is the default initrd today), so leaving it unset
    # would not exercise this assertion at all; a host (or an OLDER nixpkgs pin)
    # that turns it back off is exactly the case B23 exists to catch.
    boot.initrd.systemd.enable = false;
  })
  "expected forcing system.build.toplevel to fail (systemd-credential writes are silently discarded without boot.initrd.systemd.enable) but it succeeded"
)
