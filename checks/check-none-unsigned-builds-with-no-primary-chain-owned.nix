# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-none-unsigned, ... }:
(check "none-unsigned/builds-with-no-primary-chain-owned"
  (cfg-none-unsigned.systemd.services ? "nixboot-extra-entry-rescue")
  "systemd.services keys: ${builtins.toJSON (builtins.attrNames cfg-none-unsigned.systemd.services)}"
)
