# SPDX-License-Identifier: MIT OR Apache-2.0
{
  nixpkgs,
  system,
  evalFailsBuild,
  systemdInitrdOptionPresent,
  check,
  ...
}:
# nixpkgs REMOVED boot.initrd.systemd.enable (the scripted initrd is gone; the systemd
# initrd is the only one), so "the systemd initrd is switched off" is no longer
# representable -- and setting the removed option throws instead of failing B23's
# assertion. On such a pin the requirement holds by construction, so this check degrades
# to a green "skipped" result. On older pins, where the option still exists, the original
# failure proof runs unchanged.
if systemdInitrdOptionPresent then
  (check "remoteunlock/sealed-without-systemd-initrd/eval-fails"
    (evalFailsBuild {
      nixboot.remoteUnlock.enable = true;
      nixboot.remoteUnlock.authorizedKeys = [ "ssh-ed25519 AAAAfake test@example" ];
      nixboot.secureBoot.enable = true;
      nixboot.loader.program = "lanzaboote";
      nixboot.secureBoot.pkiBundle = "/nix/lanzaboote/pki";
      # boot.initrd.systemd.enable EXPLICITLY false -- older nixpkgs defaults this to
      # true (systemd stage-1 has been the default initrd for a while), so leaving it
      # unset would not exercise this assertion at all; a host (or an OLDER nixpkgs pin)
      # that turns it back off is exactly the case B23 exists to catch.
      boot.initrd.systemd.enable = false;
    })
    "expected forcing system.build.toplevel to fail (systemd-credential writes are silently discarded without boot.initrd.systemd.enable) but it succeeded"
  )
else
  (check "remoteunlock/sealed-without-systemd-initrd/eval-fails" true
    "skipped: boot.initrd.systemd.enable was removed upstream, so the systemd initrd cannot be switched off (the B23 requirement holds by construction)"
  )
