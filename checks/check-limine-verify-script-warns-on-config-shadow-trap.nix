# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  evalFailsBuild,
  check,
  cfg-limine,
  ...
}:
(check "limine/verify-script-warns-on-config-shadow-trap"
  (lib.hasInfix "ACTIVE config the moment" cfg-limine.systemd.services.nixboot-verify.script)
  "nixboot-verify script is missing the limine config-shadow WARN"
)

# --- limine: the systemd-boot/lanzaboote-only knobs are refused, not silently ignored -----
# `efiVariables` is set in every one of these (it has NO default -- modules/nixboot.nix's
# own header note on why guessing it is an outage) purely so the ONLY reason
# `evalFailsBuild` can fail is the assertion actually under test, not an unrelated
# required-option error masking whether that assertion is even wired correctly.
