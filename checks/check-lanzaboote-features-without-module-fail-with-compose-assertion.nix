# SPDX-License-Identifier: MIT OR Apache-2.0
# Secure Boot, boot counting and capacity retention each write a lanzaboote-owned option. On a
# host without the lanzaboote module none of those writes may leak as an undeclared-option
# evaluation error; the host must still reach the assertion list and be refused there.
{
  evalBareFailsBuild,
  bareFailedAssertionMessages,
  lib,
  pkgs,
  check,
  ...
}:
let
  composeRefused =
    host:
    evalBareFailsBuild host
    && lib.any (m: lib.hasInfix "nixosModules.lanzaboote" m) (bareFailedAssertionMessages host);
in
(check "lanzaboote-features-without-module/fail-with-compose-assertion"
  (
    composeRefused {
      nixboot.loader.program = "lanzaboote";
      nixboot.secureBoot.enable = true;
      nixboot.secureBoot.pkiBundle = "/nix/lanzaboote/pki";
      nixboot.secureBoot.keySource = "autogenerate";
    }
    && composeRefused {
      nixboot.loader.program = "lanzaboote";
      nixboot.loader.efiVariables = "removable";
      nixboot.bootCounting.tries = 3;
    }
    && composeRefused {
      nixboot.loader.program = "lanzaboote";
      nixboot.esp.capacityMiB = 512;
      nixboot.generations.keep = 4;
      nixboot.generations.capacity = {
        enable = true;
        lanzabootePackage = pkgs.hello;
      };
    }
  )
  "expected secureBoot, bootCounting and capacity retention on lanzaboote without the lanzaboote module to be refused by the compose assertion (not by a missing-option evaluation error)"
)
