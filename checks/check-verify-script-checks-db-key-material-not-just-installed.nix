# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-sb-stable,
  ...
}:
(check "verify-script-checks-db-key-material-not-just-installed"
  (lib.hasInfix "db/db.key" cfg-sb-stable.systemd.services.nixboot-verify.script)
  "nixboot-verify trusts sbctl's 'installed' line without checking the bundle actually holds key material"
)
