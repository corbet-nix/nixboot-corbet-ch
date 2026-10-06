# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  evalFor,
  check,
  ...
}:
(check "verify-script-enhances-foreignPaths-with-integrity-check" (
  let
    cfg = evalFor { nixboot.esp.foreignPaths = [ "EFI/BOOT/BOOTX64.EFI" ]; };
  in
  lib.hasInfix "intact EFI binary" cfg.systemd.services.nixboot-verify.script
) "nixboot-verify script does not check foreign .efi paths for intactness, not just existence")

# `bootctl status` reports this warning when firmware's LoaderDevicePartUUID names a
# different ESP from the one the declarative configuration mounted. The loader can still
# look healthy in that state, so pin the extra check explicitly rather than letting a
# future tidy-up reduce Check 1 back to a loader-identity-only test.
