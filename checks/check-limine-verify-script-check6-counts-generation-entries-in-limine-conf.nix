# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-limine,
  ...
}:
(check "limine/verify-script-check6-counts-generation-entries-in-limine-conf"
  (lib.hasInfix ''grep -cE '^/+\+?Generation [0-9]+$' "$esp/limine/limine.conf"'' cfg-limine.systemd.services.nixboot-verify.script)
  "nixboot-verify script is missing Check 6's limine generation-count branch"
)
