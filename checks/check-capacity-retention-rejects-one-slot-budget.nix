# SPDX-License-Identifier: MIT OR Apache-2.0
{
  evalFailsBuild,
  check,
  cfg-capacity-retention-one-slot,
  ...
}:
(check "capacity-retention/rejects-one-slot-budget" (evalFailsBuild cfg-capacity-retention-one-slot)
  "capacity retention accepted generations.keep = 1 even though it cannot preserve the booted entry while installing a candidate"
)
