# SPDX-License-Identifier: MIT OR Apache-2.0
{
  declared,
  check,
  stage,
  verify,
  pacmanHook,
  ...
}:
(check "declared/no-stage-units-before-explicit-gate" (
  !(declared.systemd.services ? "${stage}")
  && !(declared.systemd.services ? "${verify}")
  && !(declared.environment.etc ? "${pacmanHook}")
) "units: ${builtins.toJSON (builtins.attrNames declared.systemd.services)}")

# B25 --------------------------------------------------------------------
