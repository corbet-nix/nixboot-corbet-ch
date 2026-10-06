# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-none-unsigned,
  ...
}:
(check "verify-script-mentions-extraEntries"
  (lib.hasInfix "extraEntries.rescue" cfg-none-unsigned.systemd.services.nixboot-verify.script)
  "nixboot-verify script does not reference the declared extraEntries.rescue entry"
)
