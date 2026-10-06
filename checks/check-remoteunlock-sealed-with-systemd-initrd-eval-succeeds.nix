# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  evalFailsBuild,
  check,
  ...
}:
(check "remoteunlock/sealed-with-systemd-initrd/eval-succeeds"
  (
    !(evalFailsBuild {
      nixboot.remoteUnlock.enable = true;
      nixboot.remoteUnlock.authorizedKeys = [ "ssh-ed25519 AAAAfake test@example" ];
      nixboot.secureBoot.enable = true;
      nixboot.loader.program = "lanzaboote";
      nixboot.secureBoot.pkiBundle = "/nix/lanzaboote/pki";
      boot.initrd.systemd.enable = true;
    })
  )
  "expected forcing system.build.toplevel to succeed (boot.initrd.systemd.enable = true satisfies the sealed credential requirement) but it failed"
)

# --- nixboot-enroll-sb is exposed as a system.build output, like extraEntries' own
# maintainer derivations, so CI forces + shellchecks it even when no host currently
# turns on secureBoot.enrollTool.enable && secureBoot.enable -----------------------
