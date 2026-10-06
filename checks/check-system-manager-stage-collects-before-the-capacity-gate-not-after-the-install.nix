# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  stage,
  stageBeforeCapacityGate,
  ...
}:
(check "stage/collects-before-the-capacity-gate-not-after-the-install"
  (lib.hasInfix "\ncollect_stale_ukis\n" stageBeforeCapacityGate)
  "collection must run before the ESP capacity check, otherwise a full ESP deadlocks: staging needs the space that only collection frees"
)
