# SPDX-License-Identifier: MIT OR Apache-2.0
{ evalFor, check, ... }:
(check "secureboot/pkiBundle-inert-when-secureBoot-disabled"
  (
    let
      cfg = evalFor {
        nixboot.loader.program = "systemd-boot";
        nixboot.loader.efiVariables = "removable";
      };
    in
    cfg.boot.lanzaboote.pkiBundle == null
  )
  "secureBoot.enable = false must never force boot.lanzaboote.pkiBundle away from lanzaboote's own default"
)

# --- remoteUnlock.enable -> tpm_crb/tpm_tis reach the initrd's own module set ----------
