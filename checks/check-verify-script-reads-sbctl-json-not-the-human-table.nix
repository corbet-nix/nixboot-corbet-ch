# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-sb-stable,
  ...
}:
(check "verify-script-reads-sbctl-json-not-the-human-table" (
  lib.hasInfix "sbctl --disable-landlock status --json" cfg-sb-stable.systemd.services.nixboot-verify.script
  && !(lib.hasInfix "Installed:" cfg-sb-stable.systemd.services.nixboot-verify.script)
) "nixboot-verify is back to grepping sbctl's human-readable status output")
