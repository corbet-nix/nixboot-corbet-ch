# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  declared,
  staged,
  check,
  collectUnit,
  ...
}:
(check "collect/never-reclaims-the-booted-entry" (
  lib.hasInfix "Current Entry:" staged.systemd.services.${collectUnit}.script
  &&
    lib.hasInfix "firmware reports it as the entry this host booted"
      staged.systemd.services.${collectUnit}.script
  # Ownership boundary is unchanged: only the declared prefix is ever a candidate.
  && lib.hasInfix "$prefix-" staged.systemd.services.${collectUnit}.script
) "collection lost the booted-entry exclusion or its prefix ownership boundary")

# The declared set is NOT a fallback for the booted-entry check. A booted entry that is no
# longer declared is exactly the case the exclusion exists for, so if firmware cannot be asked,
# collection must delete nothing at all -- an earlier revision let that case fall through to
# `rm`, which is the very bug this whole change exists to prevent.
