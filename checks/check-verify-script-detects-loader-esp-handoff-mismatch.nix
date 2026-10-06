# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-signed-decoupled,
  ...
}:
(check "verify-script-detects-loader-esp-handoff-mismatch" (
  lib.hasInfix "loader.espHandoff" cfg-signed-decoupled.systemd.services.nixboot-verify.script
  && lib.hasInfix "different partition UUID" cfg-signed-decoupled.systemd.services.nixboot-verify.script
) "nixboot-verify script does not reject a firmware loader/declared-ESP UUID mismatch")

# esp.capacityMiB is sourced from storage's partition geometry. FAT's formatted usable
# capacity is smaller than that partition, so comparing the declaration with df's filesystem
# size permanently warns on a correct 512 MiB ESP. Keep df for occupancy, but pin the geometry
# check to the mounted device so a future tidy-up cannot reintroduce that false positive.
