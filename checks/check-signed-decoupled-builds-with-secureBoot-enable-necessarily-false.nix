# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-signed-decoupled, ... }:
(check "signed-decoupled/builds-with-secureBoot-enable-necessarily-false"
  (
    cfg-signed-decoupled.nixboot.secureBoot.enable == false
    && cfg-signed-decoupled.nixboot.loader.program == "systemd-boot"
    && cfg-signed-decoupled.systemd.services ? "nixboot-extra-entry-bmc"
  )
  "secureBoot.enable: ${builtins.toJSON cfg-signed-decoupled.nixboot.secureBoot.enable}, loader.program: ${cfg-signed-decoupled.nixboot.loader.program}"
)
