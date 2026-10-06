# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-signed-decoupled,
  ...
}:
(check "verify-script-checks-signature-when-signed"
  (lib.hasInfix "does NOT verify against" cfg-signed-decoupled.systemd.services.nixboot-verify.script)
  "nixboot-verify script has no signature-verification branch for a signed extraEntries entry"
)
