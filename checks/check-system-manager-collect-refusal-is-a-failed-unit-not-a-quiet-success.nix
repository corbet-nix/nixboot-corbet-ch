# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  staged,
  check,
  stage,
  collectUnit,
  ...
}:
(check "collect/refusal-is-a-failed-unit-not-a-quiet-success" (
  lib.hasInfix "[ \"$collect_skipped\" = no ]" staged.systemd.services.${collectUnit}.script
  # bootctl is a hard preflight requirement for the unit whose whole job is deletion.
  && lib.hasInfix "/usr/bin/bootctl" (
    lib.head (lib.splitString "collect_stale_ukis()" staged.systemd.services.${collectUnit}.script)
  )
  # Staging must NOT inherit that hard failure: collection is an aid to it, never a gate on it.
  && !(lib.hasInfix "[ \"$collect_skipped\" = no ]" staged.systemd.services.${stage}.script)
) "a refused collection must fail the collect unit, and must not block staging")
