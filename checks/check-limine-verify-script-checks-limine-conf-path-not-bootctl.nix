# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-limine,
  ...
}:
(check "limine/verify-script-checks-limine-conf-path-not-bootctl"
  (
    lib.hasInfix "limine/limine.conf" cfg-limine.systemd.services.nixboot-verify.script
    && !(lib.hasInfix "lanzastub" cfg-limine.systemd.services.nixboot-verify.script)
    && !(lib.hasInfix "Product: *systemd-boot" cfg-limine.systemd.services.nixboot-verify.script)
  )
  "nixboot-verify script does not check the limine config path, or wrongly still renders the bootctl-based Check 1 branch for a limine host"
)
