# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-sb-stable, ... }:
(check "secureboot/pkiBundle-reaches-lanzaboote-stable"
  (cfg-sb-stable.boot.lanzaboote.pkiBundle == "/nix/lanzaboote/pki")
  "got boot.lanzaboote.pkiBundle = ${builtins.toJSON cfg-sb-stable.boot.lanzaboote.pkiBundle}, expected it to match nixboot.secureBoot.pkiBundle"
)
