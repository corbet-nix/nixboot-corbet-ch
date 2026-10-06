# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-sb-autogenerate,
  ...
}:
(check "secureboot/keySource-autogenerate-applies-the-landlock-workaround"
  (lib.hasInfix "--disable-landlock" (
    cfg-sb-autogenerate.systemd.services.generate-sb-keys.serviceConfig.ExecStart or ""
  ))
  "generate-sb-keys ExecStart: ${
    builtins.toJSON (
      cfg-sb-autogenerate.systemd.services.generate-sb-keys.serviceConfig.ExecStart or null
    )
  }"
)
