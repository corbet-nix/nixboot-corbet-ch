# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-signed-decoupled, ... }:
(check "bootEntry-label-defaults-to-attribute-name" (
  cfg-signed-decoupled.nixboot.extraEntries.bmc.bootEntry.label == "bmc"
) "got: ${builtins.toJSON cfg-signed-decoupled.nixboot.extraEntries.bmc.bootEntry.label}")

# --- extra-entry history has an explicit one-UKI default -------------------------
