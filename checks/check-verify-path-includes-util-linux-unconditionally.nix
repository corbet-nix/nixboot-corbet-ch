# SPDX-License-Identifier: MIT OR Apache-2.0
{
  pkgs,
  lib,
  check,
  pathNames,
  cfg-none-unsigned,
  ...
}:
(check "verify-path-includes-util-linux-unconditionally"
  (lib.elem pkgs.util-linux cfg-none-unsigned.systemd.services.nixboot-verify.path)
  "nixboot-verify path: ${builtins.toJSON (pathNames cfg-none-unsigned)}"
)
