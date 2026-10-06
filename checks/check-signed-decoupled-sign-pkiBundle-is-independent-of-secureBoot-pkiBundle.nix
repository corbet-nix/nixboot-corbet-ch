# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-signed-decoupled,
  ...
}:
(check "signed-decoupled/sign-pkiBundle-is-independent-of-secureBoot-pkiBundle"
  (
    cfg-signed-decoupled.nixboot.extraEntries.bmc.sign.pkiBundle == "/var/lib/myhost-extra-entries-pki"
    && cfg-signed-decoupled.nixboot.secureBoot.pkiBundle == null
  )
  "sign.pkiBundle: ${builtins.toJSON cfg-signed-decoupled.nixboot.extraEntries.bmc.sign.pkiBundle}, secureBoot.pkiBundle: ${builtins.toJSON cfg-signed-decoupled.nixboot.secureBoot.pkiBundle}"
)

# --- sign.pkiBundle's default composes with secureBoot.pkiBundle -------------------
