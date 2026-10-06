# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-capacity-retention,
  ...
}:
(check "verify-script-compares-capacity-with-block-device-not-filesystem"
  (
    let
      script = cfg-capacity-retention.systemd.services.nixboot-verify.script;
      readsBlockDevice = lib.hasInfix "lsblk --bytes --nodeps --noheadings --output SIZE" script;
      reportsDeclaredGeometry = lib.hasInfix "mounted block device is 512 MiB" script;
      avoidsFilesystemGeometry = !(lib.hasInfix "sizeMiB=\"$(df --output=size" script);
    in
    readsBlockDevice && reportsDeclaredGeometry && avoidsFilesystemGeometry
  )
  (
    let
      script = cfg-capacity-retention.systemd.services.nixboot-verify.script;
    in
    "nixboot-verify capacity source: readsBlockDevice=${toString (lib.hasInfix "lsblk --bytes --nodeps --noheadings --output SIZE" script)}, reportsDeclaredGeometry=${toString (lib.hasInfix "mounted block device is 512 MiB" script)}, avoidsFilesystemGeometry=${
      toString (!(lib.hasInfix "sizeMiB=\"$(df --output=size" script))
    }"
  )
)
