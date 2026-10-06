# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  fakeToplevel,
  evalFor,
  check,
  ...
}:
(check "sign-pkiBundle-defaults-to-secureBoot-pkiBundle" (
  let
    cfg = evalFor {
      nixboot.secureBoot.pkiBundle = "/var/lib/shared-pki";
      nixboot.extraEntries.x = {
        toplevel = fakeToplevel;
        espFileName = "x.efi";
      };
    };
  in
  cfg.nixboot.extraEntries.x.sign.pkiBundle == "/var/lib/shared-pki"
) "sign.pkiBundle did not inherit secureBoot.pkiBundle by default")

# --- bootEntry.label defaults to the attribute name ---------------------------------
