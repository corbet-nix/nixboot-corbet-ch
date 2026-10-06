# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-none-unsigned,
  ...
}:
(check "verify-script-omits-db-key-material-check-without-a-pkiBundle" (
  !(lib.hasInfix "db/db.key" cfg-none-unsigned.systemd.services.nixboot-verify.script)
) "nixboot-verify asserts key material on a host that declared no pkiBundle to hold any")

# Guards the reason the check reads --json: the human table marks installed with a U+2713
# inside an English sentence, which makes matching it hostage to sbctl's phrasing and the
# unit's locale.
