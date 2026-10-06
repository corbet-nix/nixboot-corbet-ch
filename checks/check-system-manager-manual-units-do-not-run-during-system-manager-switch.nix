# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  staged,
  cutover,
  retirement,
  check,
  stage,
  verify,
  cutoverUnit,
  retireLimineUnit,
  collectUnit,
  ...
}:
(check "manual-units/do-not-run-during-system-manager-switch"
  (
    lib.all (unit: staged.systemd.services.${unit}.restartIfChanged == false) [
      stage
      verify
      collectUnit
    ]
    && cutover.systemd.services.${cutoverUnit}.restartIfChanged == false
    && retirement.systemd.services.${retireLimineUnit}.restartIfChanged == false
  )
  "every manual stage, verify, collect, cutover, and retirement unit must set restartIfChanged=false"
)
