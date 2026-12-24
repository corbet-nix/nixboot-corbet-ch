# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  evalFor,
  cfg-limine,
  check,
  ...
}:
let
  with' = program: evalFor {
    nixboot.loader.program = program;
    nixboot.loader.efiVariables = "removable";
    nixboot.verify.limine = true;
  };
  on = with' "limine";
  bios = evalFor {
    nixboot.loader.program = "limine";
    nixboot.loader.efiVariables = "removable";
    nixboot.loader.biosDevice = "/dev/disk/by-id/one";
    nixboot.verify.limine = true;
  };
  sectors = lib.hasInfix "/bin/limine bios-install /dev/disk/by-id/one && ";
  reads = lib.hasInfix "/bin/nixboot-verify-limine";
in
(check "limine/verify-limine-reads-the-menu-back"
  (
    reads on.boot.loader.limine.extraInstallCommands
    && reads on.systemd.services.nixboot-verify.script
    # the boot sectors are written, and their status taken, where there are any
    && sectors bios.boot.loader.limine.extraInstallCommands
    && !(lib.hasInfix "bios-install" on.boot.loader.limine.extraInstallCommands)
    # only where it was asked for
    && !(reads cfg-limine.boot.loader.limine.extraInstallCommands)
    && !(reads cfg-limine.systemd.services.nixboot-verify.script)
    && lib.any (a: !a.assertion && lib.hasInfix "nixboot.verify.limine" a.message) (with' "systemd-boot").assertions
  )
  "nixboot.verify.limine must reach limine's installer and nixboot-verify when it is on, neither when it is off, and be refused with another loader"
)
