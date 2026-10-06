# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  declared,
  staged,
  check,
  stage,
  ...
}:
(check "stage/capacity-failure-names-the-shortfall-in-declared-units"
  (
    lib.hasInfix "insufficient ESP capacity" staged.systemd.services.${stage}.script
    && lib.hasInfix "MiB, have" staged.systemd.services.${stage}.script
    && lib.hasInfix "no ESP files were changed" staged.systemd.services.${stage}.script
  )
  "a capacity failure must state need and have in MiB -- the unit every ESP budget in this family is declared in"
)

# Every command these scripts run must be absolute or preflight-checked. A bare name resolves
# against the unit's PATH, which on a system-manager host holds no native tools at all, and the
# result is a bare 127 instead of this backend's named "required native command is absent".
