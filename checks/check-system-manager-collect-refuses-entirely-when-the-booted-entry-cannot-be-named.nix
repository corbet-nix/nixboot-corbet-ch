# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  staged,
  check,
  collectUnit,
  ...
}:
(check "collect/refuses-entirely-when-the-booted-entry-cannot-be-named"
  (lib.all (marker: lib.hasInfix marker staged.systemd.services.${collectUnit}.script) [
    "/usr/bin/bootctl is absent"
    "reports a different partition UUID"
    "did not report a Current Entry"
    "refusing to collect anything"
    "collect_skipped=yes"
  ])
  "collection must refuse outright when bootctl is absent, reports a different ESP, or names no Current Entry"
)
