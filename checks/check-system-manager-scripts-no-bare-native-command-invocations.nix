# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  retirement,
  check,
  ...
}:
(check "scripts/no-bare-native-command-invocations"
  (lib.all (
    script:
    !(lib.hasInfix "$(head " script)
    && !(lib.hasInfix "| sed " script)
    && !(lib.hasInfix "$(dirname " script)
  ) (map (unit: unit.script) (lib.attrValues retirement.systemd.services)))
  "a script invokes head/sed/dirname by bare name; use /usr/bin/<tool> and add it to that script's preflight loop"
)
