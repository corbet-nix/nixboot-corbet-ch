# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  evalFor,
  check,
  ...
}:
(check "no-entries-declared/verify-script-skips-cleanly" (
  let
    cfg = evalFor { };
  in
  lib.hasInfix "SKIP  extraEntries: none declared" cfg.systemd.services.nixboot-verify.script
) "nixboot-verify script does not SKIP cleanly when nixboot.extraEntries is empty")

# --- media.usb.enable (B17): usable standalone, adds exactly the USB-controller
# modules, and cross-checks against loader.efiVariables without ever overriding it ---
