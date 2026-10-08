# SPDX-License-Identifier: MIT OR Apache-2.0
# When a fleet composes the lanzaboote module globally but a host uses another loader, nixboot
# stays the single owner of `boot.lanzaboote.enable`: its mkOverride 500 write beats a profile's
# mkDefault true, so lanzaboote cannot be enabled next to limine/systemd-boot.
{
  evalFor,
  lib,
  check,
  ...
}:
let
  limine = evalFor {
    nixboot.loader.program = "limine";
    nixboot.loader.efiVariables = "removable";
    boot.lanzaboote.enable = lib.mkDefault true;
  };
  systemdBoot = evalFor {
    nixboot.loader.program = "systemd-boot";
    nixboot.loader.efiVariables = "removable";
    boot.lanzaboote.enable = lib.mkDefault true;
  };
in
(check "composed-lanzaboote-with-other-loader/keeps-enable-false"
  (!limine.boot.lanzaboote.enable && !systemdBoot.boot.lanzaboote.enable)
  "got boot.lanzaboote.enable = ${builtins.toJSON limine.boot.lanzaboote.enable} under limine and ${builtins.toJSON systemdBoot.boot.lanzaboote.enable} under systemd-boot, expected false for both (nixboot owns the knob when the module is composed)"
)
