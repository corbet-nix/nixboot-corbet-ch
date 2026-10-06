# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  lib,
  retentionSource,
  check,
  ...
}:
(check "capacity-retention/preserves-exact-loader-entry"
  (
    lib.hasInfix "exact booted entry" retentionSource
    && lib.hasInfix "stable_entry" retentionSource
    && !(lib.hasInfix "readlink -f /run/current-system" retentionSource)
  )
  "capacity retention regressed to reconstructing a generation-number match from mutable /run/current-system"
)

# The guard this replaced refused EVERY loader/ESP UUID mismatch. On a host whose boot medium
# is rebuilt from the system running on it, sgdisk hands the ESP a fresh partition GUID while
# firmware's LoaderDevicePartUUID keeps naming the old one -- that variable is written once, at
# boot, so no installation can refresh it. Every switch then died inside the bootloader
# installer, INCLUDING the switch needed to reach the reboot that is the only thing which
# clears the recording: three generations were built, profile-linked, and never activated. The
# refusal is right only when the mismatch is genuinely ambiguous, and that question is answered
# by the live partition table, never by the existence of the warning -- these string checks pin
# that the decision reads `lsblk` and knows the ESP type GUID, and the two execution proofs
# below (`lanzaboote-retention-*`) pin which way it actually goes in each direction.
