# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  evalFailsBuild,
  systemdInitrdOn,
  check,
  ...
}:
# nixpkgs REMOVED boot.initrd.systemd.enable (the scripted initrd is gone; the systemd
# initrd is the only one): SETTING the removed option throws, so `systemdInitrdOn` only
# writes it while this nixpkgs still declares it as a live (visible) option. On a pin
# where it is gone the systemd initrd is unconditional, which is exactly the state this
# check wants to prove a sealed remote-unlock host can reach.
(check "remoteunlock/sealed-with-systemd-initrd/eval-succeeds"
  (
    !(evalFailsBuild (
      {
        nixboot.remoteUnlock.enable = true;
        nixboot.remoteUnlock.authorizedKeys = [ "ssh-ed25519 AAAAfake test@example" ];
        nixboot.secureBoot.enable = true;
        nixboot.loader.program = "lanzaboote";
        nixboot.secureBoot.pkiBundle = "/nix/lanzaboote/pki";
      }
      // systemdInitrdOn
    ))
  )
  "expected forcing system.build.toplevel to succeed (the systemd initrd satisfies the sealed credential requirement) but it failed"
)

# --- nixboot-enroll-sb is exposed as a system.build output, like extraEntries' own
# maintainer derivations, so CI forces + shellchecks it even when no host currently
# turns on secureBoot.enrollTool.enable && secureBoot.enable -----------------------
