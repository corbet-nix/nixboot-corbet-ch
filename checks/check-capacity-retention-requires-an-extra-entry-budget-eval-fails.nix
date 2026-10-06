# SPDX-License-Identifier: MIT OR Apache-2.0
{
  pkgs,
  fakeToplevel,
  evalFailsBuild,
  check,
  ...
}:
(check "capacity-retention/requires-an-extra-entry-budget/eval-fails" (evalFailsBuild {
  nixboot.loader.program = "lanzaboote";
  nixboot.esp.capacityMiB = 512;
  nixboot.generations.capacity = {
    enable = true;
    lanzabootePackage = pkgs.hello;
  };
  nixboot.extraEntries.rescue = {
    toplevel = fakeToplevel;
    espFileName = "myhost-rescue.efi";
  };
}) "expected capacity retention with an unbudgeted extra entry to fail but it succeeded")
