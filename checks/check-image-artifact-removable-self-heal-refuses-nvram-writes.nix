# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-image-artifact,
  ...
}:
(check "image-artifact/removable-self-heal-refuses-nvram-writes"
  (lib.hasInfix "--no-variables" cfg-image-artifact.systemd.services.nixboot-self-heal.serviceConfig.ExecStart)
  "removable handoff self-heal would write firmware variables"
)
