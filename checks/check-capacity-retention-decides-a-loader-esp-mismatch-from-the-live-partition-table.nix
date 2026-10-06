# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  retentionSource,
  check,
  ...
}:
(check "capacity-retention/decides-a-loader-esp-mismatch-from-the-live-partition-table"
  (
    lib.hasInfix "firmware booted a different ESP" retentionSource
    && lib.hasInfix "lsblk --noheadings --raw --output PARTUUID,PARTTYPE" retentionSource
    && lib.hasInfix "c12a7328-f81f-11d2-ba4b-00a0c93ec93b" retentionSource
    && lib.hasInfix "LoaderDevicePartUUID" retentionSource
  )
  "capacity retention no longer decides a firmware loader/declared-ESP mismatch from the live partition table"
)

# --- systemd wiring: async by the timer, never wantedBy multi-user.target ----------
