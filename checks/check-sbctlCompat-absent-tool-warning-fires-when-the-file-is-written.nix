# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  evalFor,
  check,
  ...
}:
(check "sbctlCompat-absent-tool-warning-fires-when-the-file-is-written" (
  let
    cfg = evalFor {
      nixboot.secureBoot.pkiBundle = "/nix/lanzaboote/pki";
      nixboot.tools.sbctl.enable = false;
    };
  in
  lib.any (w: lib.hasInfix "tools.sbctl.enable is false" w) cfg.warnings
) "no warning for a written /etc/sbctl/sbctl.conf whose sbctl binary is absent")
