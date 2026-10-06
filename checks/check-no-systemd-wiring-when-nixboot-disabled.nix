# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-disabled-still-exposes-maintainer, ... }:
(check "no-systemd-wiring-when-nixboot-disabled"
  (!(cfg-disabled-still-exposes-maintainer.systemd.services ? "nixboot-extra-entry-rescue"))
  "systemd.services keys: ${builtins.toJSON (builtins.attrNames cfg-disabled-still-exposes-maintainer.systemd.services)}"
)
